--- dlls/ntdll/unix/signal_x86_64.c.orig
+++ dlls/ntdll/unix/signal_x86_64.c
@@ -26,6 +26,9 @@
 
 #include "config.h"
 
+#ifdef __FreeBSD__
+#include <dlfcn.h>
+#endif
 #include <assert.h>
 #include <pthread.h>
 #include <signal.h>
@@ -3054,6 +3057,27 @@
     if (siginfo->si_code == SIGSYS_DISPATCH)
     {
         ULONG64 syscall_nr = siginfo->si_syscall;
+        Dl_info dl;
+
+        /* A trap inside a host ELF library is a FreeBSD syscall made while SUD was
+         * still armed, not a Windows one.  Run it again with SUD left off. */
+        if (dladdr( (void *)RIP_sig(ucontext), &dl ))
+        {
+            static int reports;
+
+            if (reports < 32)
+            {
+                reports++;
+                MESSAGE( "sudhost %04x: nr %u in %s (%s) rip %#lx rsp %#lx\n",
+                         (int)GetCurrentThreadId(), (unsigned int)syscall_nr,
+                         dl.dli_sname ? dl.dli_sname : "?", dl.dli_fname,
+                         (unsigned long)RIP_sig(ucontext), (unsigned long)RSP_sig(ucontext) );
+            }
+            RAX_sig(ucontext) = syscall_nr;
+            R10_sig(ucontext) = RCX_sig(ucontext);  /* 4th argument */
+            RIP_sig(ucontext) -= 2;                 /* back to the syscall instruction */
+            return;
+        }
         if (fbsd_sud_translate_syscalls)
         {
             unsigned int i;
