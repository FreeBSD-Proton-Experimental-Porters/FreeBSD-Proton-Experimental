--- dlls/ntdll/unix/virtual.c.orig
+++ dlls/ntdll/unix/virtual.c
@@ -729,7 +729,8 @@
     ptr = mmap( start, size, prot, MAP_TRYFIXED | MAP_PRIVATE | MAP_ANON | flags, -1, 0 );
 #elif defined(__FreeBSD__) || defined(__FreeBSD_kernel__)
     ptr = mmap( start, size, prot, MAP_FIXED | MAP_EXCL | MAP_PRIVATE | MAP_ANON | flags, -1, 0 );
-    if (ptr == MAP_FAILED && errno == EINVAL) errno = EEXIST;
+    /* MAP_EXCL reports an occupied range as ENOMEM (KERN_NO_SPACE), not EINVAL */
+    if (ptr == MAP_FAILED && (errno == EINVAL || errno == ENOMEM)) errno = EEXIST;
 #elif defined(__APPLE__)
     mach_vm_address_t result = (mach_vm_address_t)start;
     kern_return_t ret = mach_vm_map( mach_task_self(), &result, size, 0, VM_FLAGS_FIXED,
