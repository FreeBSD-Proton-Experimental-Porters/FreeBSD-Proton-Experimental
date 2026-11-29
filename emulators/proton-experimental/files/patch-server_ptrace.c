--- server/ptrace.c.orig
+++ server/ptrace.c
@@ -304,6 +304,22 @@
 /* read a long from a thread address space */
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
     if ( *data == -1 && errno)
@@ -311,6 +327,7 @@
         file_set_error();
         return -1;
     }
+#endif
     return 0;
 }
 
@@ -325,6 +342,25 @@
         if (read_thread_long( thread, addr, &old_data ) == -1) return -1;
         data = (data & mask) | (old_data & ~mask);
     }
+#if defined(__FreeBSD__) && defined(__LP64__)
+    /* PT_WRITE_D takes an int data argument, so use PT_IO to write a full 64-bit word. */
+    {
+        struct ptrace_io_desc io = { .piod_op = PIOD_WRITE_D, .piod_offs = addr,
+                                     .piod_addr = &data, .piod_len = sizeof(data) };
+
+        if ((res = ptrace( PT_IO, get_ptrace_pid(thread), (caddr_t)&io, 0 )) == -1)
+        {
+            file_set_error();
+            return -1;
+        }
+        if (io.piod_len != sizeof(data))
+        {
+            set_error( STATUS_PARTIAL_COPY );
+            return -1;
+        }
+        return 0;
+    }
+#endif
     if ((res = ptrace( PTRACE_POKEDATA, get_ptrace_pid(thread), (caddr_t)addr, data )) == -1)
         file_set_error();
     return res;
