#!/usr/bin/env ruby
# encoding: UTF-8

require 'fileutils'
require_relative '../../bin/.utils'

NEW_WOW64 = ENV['PROTON_USE_WOW64'] == '1'

I386_PKG_ROOT = if !NEW_WOW64
  ENV['LSU_i386_PKG_ROOT'] || ENV['WINE_i386_ROOT'] || File.join(ENV['HOME'], '.i386-wine-pkg')
else
  '/'
end

KNOWN_VERSIONS = {
   '9.0' => {appId: 2805730},
  '10.0' => {appId: 3658110},
  '11.0' => {appId: 4628710}
}

def safe_system(*args)
  raise "Command failed: #{args.join(' ').inspect}" if !system(*args)
end

def set_up_file(path)
  if !File.exist?(path)
    yield path
    if !File.exist?(path)
      raise "Failed to create/download #{path}"
    end
  end
end

def set_up_files(*paths)
  if paths.any?{|p| !File.exist?(p)}
    yield paths
    for p in paths
      raise "Failed to create/download #{p}" if !File.exist?(p)
    end
  end
end

# Each mode needs its own tree: files/bin/wine and the i386 DLL links differ.
PROTON_SUBDIR = NEW_WOW64 ? 'new-wow64' : 'old-wow64'

wine64_bin = '/usr/local/wine-proton-11/bin/wine64'
wine32_bin = File.join(I386_PKG_ROOT, 'usr/local/wine-proton-11/bin/wine')

if !File.exist?(wine64_bin)
  perr "#{wine64_bin} doesn't exist!"
  perr "Install wine-proton-11 first."
  exit(1)
end

if !File.exist?(wine32_bin)
  perr "#{wine32_bin} doesn't exist!"
  exit(1)
end

PROTON_VERSION = `#{wine64_bin} --version`.chomp.delete_prefix("wine-")
if !KNOWN_VERSIONS[PROTON_VERSION]
  perr "Found #{wine64_bin} version #{PROTON_VERSION}, expected#{KNOWN_VERSIONS.keys.size > 1 ? ':' : ''} #{KNOWN_VERSIONS.keys.join(', ')}."
  exit(1)
end

if PROTON_VERSION.to_i < 10 || !NEW_WOW64
  wine32_version = `#{wine32_bin} --version`.chomp.delete_prefix("wine-")
  if PROTON_VERSION != wine32_version
    perr "#{wine64_bin} (#{PROTON_VERSION}) and #{wine32_bin} (#{wine32_version}) versions must match each other."
    exit(1)
  end
end

# we expect a PE Wine build
raise if !File.exist?('/usr/local/wine-proton-11/lib/wine/x86_64-windows')
raise if !File.exist?(File.join(I386_PKG_ROOT, 'usr/local/wine-proton-11/lib/wine/i386-windows'))

PROTON_DIR = find_steamapp_dir("Proton #{PROTON_VERSION}") || find_steamapp_dir("Proton #{PROTON_VERSION} (Beta)")
if !PROTON_DIR
  perr "Can't find the Proton #{PROTON_VERSION} directory!"
  perr "Try `steam \"steam://install/#{KNOWN_VERSIONS[PROTON_VERSION][:appId]}\"` if it's not installed."
  exit(1)
end

def set_up()

  init_tmp_dir()

  $setup_steps = []
  $setup_state = nil
  def set_setup_state(state)
    if state != $setup_state
      case state
        when :proton
          pwarn "Found Proton #{PROTON_VERSION} at #{PROTON_DIR}"
          pwarn "Copying files from Proton #{PROTON_VERSION}..."
        when :steamrt
          pwarn "Found Steam Linux Runtime at #{STEAMRT_DIR}"
          pwarn "Copying files from Steam Runtime..."
        when :symlinks
          pwarn "Creating symlinks..."
        when :manifest
          pwarn "Registering wine-proton-11 as a compatibility tool..."
        when :done
          if $setup_steps.empty?
            pwarn "Nothing to do"
          else
            pwarn "Done"
          end
      end
      if !$setup_steps.include?(state)
        $setup_steps << state
      else
        raise "#{$setup_steps.inspect} + #{state.inspect}"
      end
      $setup_state = state
    end
  end

  Dir.chdir(LSU_TMPDIR_PATH) do

    set_up_file('FreeBSD_Proton') do
      FileUtils.mkdir_p('FreeBSD_Proton')
    end

    Dir.chdir('FreeBSD_Proton') do

      set_up_file("proton_#{PROTON_VERSION}-#{PROTON_SUBDIR}") do |target|
        FileUtils.mkdir_p(target)
      end

      Dir.chdir("proton_#{PROTON_VERSION}-#{PROTON_SUBDIR}") do

        for file in %w(filelock.py user_settings.sample.py LICENSE LICENSE.OFL proton_3.7_tracked_files version)
          set_up_file(file) do
            set_setup_state(:proton)
            FileUtils.cp(File.join(PROTON_DIR, file), '.')
          end
        end

        set_up_file('proton') do |target|
          set_setup_state(:proton)
          FileUtils.cp(File.join(PROTON_DIR, 'proton'), "#{target}.bak")

          str = File.read("#{target}.bak")

          # Mirror Proton output to console and log file when logging is enabled.
          logging_patch = <<'PYTHON'
    def lsu_log_stream(self):
        if self.log_file is None:
            return None

        if not hasattr(self, "_lsu_log_tee"):
            self.log_file.flush()
            self._lsu_log_tee = subprocess.Popen(["/usr/bin/tee", "-a", os.path.abspath(self.log_file.name)], stdin=subprocess.PIPE, stdout=sys.stderr, bufsize=0)

        return self._lsu_log_tee.stdin

    def run_proc(self, args, local_env=None):
PYTHON

          raise "Cannot patch Proton logging" unless str.sub!('    def run_proc(self, args, local_env=None):', logging_patch.chomp)

          raise "Cannot patch Proton output streams" unless str.gsub!(', stderr=self.log_file, stdout=self.log_file', ', stderr=self.lsu_log_stream(), stdout=self.lsu_log_stream()')

          # Proton doesn't know anything about LD_ vs LD_32_ distinction
          raise if !str.gsub!('ld_path_var = "LD_LIBRARY_PATH"',              'ld_path_var = "__LD_LIBRARY_PATH"')

          raise if !str.gsub!('= find_nvidia_wine_dll_dir()',                 '= None')

          # Remove wine-preloader use in script as it currently segfaults on FreeBSD
          raise if !str.gsub!('#run with winepreloader directly to avoid restart through start.exe', '')

          raise if !str.gsub!('self.env["WINELOADERNOEXEC"] = "1"',           '')

          raise if !str.gsub!('g_proton.lib_dir + "/wine/x86_64-unix/wine-preloader", ', '')

          # Wine Mono may delete its .NET placeholders through symlinks.
          # Keep the package-managed originals safe by copying these into the prefix.
          mono_dlls = %w(
            aspnet_regiis.exe diasymreader.dll fusion.dll mscorwks.dll
            ngen.exe presentationfontcache.exe regasm.exe regsvcs.exe
            servicemodelreg.exe
          ).join(',')
          marker = '            # If any of this info changes, we must rerun the tasks below'
          raise "Cannot patch Proton DLL copy patterns" unless str.sub!(marker) {
            "            builtin_dll_copy += \",#{mono_dlls}\"\n\n#{marker}"
          }

          # Use host GStreamer plugins.
          raise if !str.gsub!('self.env["GST_PLUGIN_SYSTEM_PATH_1_0"] = \':\'.join([lib + "/gstreamer-1.0" for lib in ld_library_path])',
                               'self.env["GST_PLUGIN_SYSTEM_PATH_1_0"] = "/usr/local/lib/gstreamer-1.0"')

          File.write(target, str)
          File.chmod(0700, target)
        end

        set_up_file('files') do |target_dir|

          set_setup_state(:proton)
          FileUtils.mkdir_p("#{target_dir}.tmp")

          paths = Dir.chdir(File.join(PROTON_DIR, 'files')) do
            Dir[
              '{lib*,lib/x86_64-linux-gnu}/libopenxr_loader.so.*',
              'lib*/libsteam_api.so',
              'lib*/vkd3d',
              'lib*/wine/*/*steam*',
              'lib*/wine/*/vrclient*',
              'lib*/wine/*/wineopenxr.dll*',
              'lib*/wine/icu',
              'lib*/wine/igdext',
              'lib*/wine/d7vk',
              'lib*/wine/dxvk-sarek',
              'lib*/wine/dxvk',
              'lib*/wine/nvapi',
              'lib*/wine/vkd3d-proton',
              'share/default_pfx',
              'share/fonts',
              'share/openxr',
              'share/wine/fonts',
              'share/wine/wine.inf'
            ]
          end

          if PROTON_VERSION.to_i > 10
            paths.append('share/openxr/wineopenxr64.json')
          end

          for path in paths
            target = File.join("#{target_dir}.tmp", path)
            if !File.exist?(target)
              FileUtils.mkdir_p(File.dirname(target))
              FileUtils.ln_s(File.join(PROTON_DIR, 'files', path), target)
            end
          end

          Dir.chdir(File.join("#{target_dir}.tmp", 'lib/wine/i386-windows')) do
            for file in Dir[File.join(I386_PKG_ROOT, 'usr/local/wine-proton-11/lib/wine/i386-windows/*')]
              if !File.exist?(File.basename(file))
                set_setup_state(:symlinks)
                safe_system('ln', '-s', file)
              end
            end
          end

          Dir.chdir(File.join("#{target_dir}.tmp", "#{PROTON_VERSION.to_i < 10 ? 'lib64' : 'lib'}/wine/x86_64-windows")) do
            for file in Dir['/usr/local/wine-proton-11/lib/wine/x86_64-windows/*']
              if !File.exist?(File.basename(file))
                set_setup_state(:symlinks)
                safe_system('ln', '-s', file)
              end
            end
          end

          set_up_file(File.join("#{target_dir}.tmp", 'bin')) do |target|
            set_setup_state(:symlinks)
            FileUtils.mkdir_p(target)
            Dir.chdir(target) do
              for file in Dir['/usr/local/wine-proton-11/bin/{msidb,wine,wine64,wineserver}']
                # bin/wine is the old WoW64 wrapper (it runs the i386 Wine), so
                # new WoW64 has to point "wine" at the 64-bit loader instead.
                if NEW_WOW64 && File.basename(file) == 'wine'
                  safe_system('ln', '-s', '/usr/local/wine-proton-11/lib/wine/x86_64-unix/wine', 'wine')
                else
                  safe_system('ln', '-s', file)
                end
              end
            end
          end

          if PROTON_VERSION.to_i >= 10
            set_up_file(File.join("#{target_dir}.tmp", 'bin-wow64')) do |target|
              set_setup_state(:symlinks)
              FileUtils.mkdir_p(target)
              Dir.chdir(target) do
                for file in Dir['/usr/local/wine-proton-11/bin-wow64/{msidb,wine,wineserver}']
                  safe_system('ln', '-s', file)
                end
              end
            end
          end

          FileUtils.mv("#{target_dir}.tmp", target_dir)
        end # files

        if PROTON_VERSION.to_i >= 11
          wine_dir = 'files/lib/wine/x86_64-unix'
          wine_loader = '/usr/local/wine-proton-11/lib/wine/x86_64-unix/wine'

          # The old run.sh could create a link named x86_64-unix instead of wine.
          if File.symlink?(wine_dir) && File.readlink(wine_dir) == wine_loader
            File.unlink(wine_dir)
          end
          raise "Unexpected symlink: #{wine_dir}" if File.symlink?(wine_dir)
          raise "Missing Wine loader: #{wine_loader}" unless File.executable?(wine_loader)

          set_up_file(File.join(wine_dir, 'wine')) do |target|
            set_setup_state(:symlinks)
            FileUtils.mkdir_p(wine_dir)
            FileUtils.ln_sf(wine_loader, target)
          end

          # contrib is optional in upstream Proton redistributable builds.
          contrib = File.join(PROTON_DIR, 'contrib')
          if File.directory?(contrib)
            set_up_file('contrib') do |target|
              set_setup_state(:symlinks)
              FileUtils.ln_sf(contrib, target)
            end
          end
        end

      end # proton_#{PROTON_VERSION}
    end # FreeBSD_Proton

    set_up_file('steamclient.so.patched') do |target|
      safe_system(File.join(__dir__, 'patch-dt_init.rb'), File.join(STEAM_ROOT_PATH, 'linux32/steamclient.so'), target)
    end
  end # LSU_TMPDIR_PATH

  set_setup_state(:done)
end

def run(args)
    if NEW_WOW64
      # With WINESERVER set, the port's loader patch picks bin/wine (i386) for
      # 32-bit programs even when WINEARCH=wow64.
      ENV.delete('WINESERVER')
    else
      # The port's loader patch derives bin/wine and bin/wine64 from WINESERVER.
      # Without it, 32-bit programs silently fall back to new WoW64.
      ENV['WINESERVER'] = '/usr/local/wine-proton-11/bin/wineserver'
      ENV['WINE_i386_ROOT'] = I386_PKG_ROOT
      ENV.delete('WINE_NO_WOW64')
      # Stop the Proton script from enabling new WoW64 for certain games.
      ENV['PROTON_USE_WOW64'] = '0'
    end

    ENV['LSU_STEAMCLIENT_PATH']     = File.join(STEAM_ROOT_PATH, 'linux32/steamclient.so')
    ENV['LSU_STEAMCLIENT_ALT_PATH'] = File.join(LSU_TMPDIR_PATH, 'steamclient.so.patched')

    ENV['LD_32_PRELOAD'] = [
      File.expand_path('../../lib32/dt_init-fix.so', __dir__),
      ENV['LD_32_PRELOAD']
    ].compact.join(':')

    ENV['LD_32_LIBRARY_PATH'] = [
      File.join(LSU_TMPDIR_PATH, "FreeBSD_Proton/proton_#{PROTON_VERSION}-#{PROTON_SUBDIR}/files/lib/i386-linux-gnu"),
      File.join(LSU_TMPDIR_PATH, "FreeBSD_Proton/proton_#{PROTON_VERSION}-#{PROTON_SUBDIR}/files/lib")
    ].join(':')
    ENV['LD_LIBRARY_PATH']    = [
      File.join(LSU_TMPDIR_PATH, "FreeBSD_Proton/proton_#{PROTON_VERSION}-#{PROTON_SUBDIR}/files/lib/x86_64-linux-gnu"),
      File.join(LSU_TMPDIR_PATH, "FreeBSD_Proton/proton_#{PROTON_VERSION}-#{PROTON_SUBDIR}/files/lib64"),
    ].join(':')

    ENV['DISABLE_VK_LAYER_VALVE_steam_overlay_1'] = '1' # avoids ubuntu12_32/steamoverlayvulkanlayer.so crash
    #~ ENV['DXVK_HUD']  ||= 'frametimes,version,devinfo,fps'
    ENV['WINEDEBUG'] ||= 'warn+module,warn+seh'

    cmd = [
      ENV['LSU_SHIM_WRAPPER'] || 'c6-shim-env',
      File.expand_path('../../bin/lsu-wine-env', __dir__),
      File.join(LSU_TMPDIR_PATH, "FreeBSD_Proton/proton_#{PROTON_VERSION}-#{PROTON_SUBDIR}/proton"),
      *args
    ]
    pwarn format_cmd(cmd)
    exec(*cmd)
end

case ARGV[0]
  when 'run', 'waitforexitandrun'
    set_up()
    run(ARGV[0..-1])
  else
    perr "Unknown command #{ARGV[0]}"
    exit(1)
end
