--- dlls/ntdll/unix/signal_x86_64.c.orig
+++ dlls/ntdll/unix/signal_x86_64.c
@@ -3272,6 +3272,14 @@
 {
     struct amd64_thread_data *thread_data = amd64_thread_data();
     void *pthread_teb = thread_data->pthread_teb;
+    ucontext_t *ucontext = _ucp;
+    register_t rip = ucontext->uc_mcontext.mc_rip;
+    __typeof__(thread_data->syscall_dispatch) saved = thread_data->syscall_dispatch;
+
+    /* libthr calls sigprocmask() before it reaches our handler.  If the signal
+     * arrived in Windows code, SUD would trap that FreeBSD syscall (340 = 0x154)
+     * and treat it as a Windows one, so allow syscalls first. */
+    thread_data->syscall_dispatch = 0; /* SYSCALL_DISPATCH_FILTER_ALLOW */
 
     if (pthread_teb)
     {
@@ -3309,6 +3317,10 @@
     }
 
     libthr_signal_handlers[sig - 1](sig, info, _ucp);
+
+    /* if nothing redirected the thread or re-armed SUD, put the selector back */
+    if (!thread_data->syscall_dispatch && ucontext->uc_mcontext.mc_rip == rip)
+        thread_data->syscall_dispatch = saved;
 }
 
 extern int __sys_sigaction(int, const struct sigaction * restrict, struct sigaction * restrict);
