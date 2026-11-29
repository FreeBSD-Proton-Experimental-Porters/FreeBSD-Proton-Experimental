--- server/ptrace.c.orig
+++ server/ptrace.c
@@ -305,4 +305,20 @@
 static int read_thread_long( struct thread *thread, void *addr, unsigned long *data )
 {
+#if defined(__FreeBSD__) && defined(__LP64__)
+    /* PT_READ_D returns an int even when a server word is 64 bits. */
+    struct ptrace_io_desc io = { .piod_op = PIOD_READ_D, .piod_offs = addr,
+                                 .piod_addr = data, .piod_len = sizeof(*data) };
+
+    if (ptrace( PT_IO, get_ptrace_pid(thread), (caddr_t)&io, 0 ) == -1)
+    {
+        file_set_error();
+        return -1;
+    }
+    if (io.piod_len != sizeof(*data))
+    {
+        set_error( STATUS_PARTIAL_COPY );
+        return -1;
+    }
+#else
     errno = 0;
     *data = ptrace( PTRACE_PEEKDATA, get_ptrace_pid(thread), (caddr_t)addr, 0 );
@@ -312,4 +328,5 @@
         return -1;
     }
+#endif
     return 0;
 }
