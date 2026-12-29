--- dlls/ntdll/unix/signal_x86_64.c.orig
+++ dlls/ntdll/unix/signal_x86_64.c
@@ -2702,6 +2702,27 @@
         return;
 
     init_handler( sigcontext );
+
+#ifdef __FreeBSD__
+    /* FreeBSD can resume 32-bit code with the 64-bit thread base behind %fs.
+     * sigreturn reloads fsbase from mc_fsbase, so put the TEB32 there and retry. */
+    if (CS_sig(ucontext) == cs32_sel &&
+        ucontext->uc_mcontext.mc_fsbase == (register_t)amd64_thread_data()->pthread_teb)
+    {
+        static int reports;
+
+        if (reports < 16)
+        {
+            reports++;
+            MESSAGE( "badfs %04x: fixing fsbase at eip %08x\n",
+                     (int)GetCurrentThreadId(), (unsigned int)RIP_sig(ucontext) );
+        }
+        ucontext->uc_mcontext.mc_fsbase = (register_t)(ULONG_PTR)get_wow_teb( NtCurrentTeb() );
+        leave_handler( ucontext );
+        return;
+    }
+#endif
+
     rec.ExceptionAddress = (void *)RIP_sig(ucontext);
     save_context( &context, ucontext );
 
