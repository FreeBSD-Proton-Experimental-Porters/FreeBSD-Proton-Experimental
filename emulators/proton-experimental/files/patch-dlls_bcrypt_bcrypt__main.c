From: Local LMU compatibility build
Subject: [PATCH] bcrypt: Support KDF_SECRET_APPEND for hash KDF

Le Mans Ultimate 1.4 uses KDF_SECRET_APPEND during its online handshake.
GE-Proton11-6 already supports KDF_SECRET_PREPEND; extend that implementation
to place append buffers after the derived secret before hashing.

diff --git dlls/bcrypt/bcrypt_main.c dlls/bcrypt/bcrypt_main.c
index 1d70a29..61d7189 100644
--- dlls/bcrypt/bcrypt_main.c
+++ dlls/bcrypt/bcrypt_main.c
@@ -2709,7 +2709,7 @@ static NTSTATUS derive_key_hash( struct secret *secret, BCryptBufferDesc *desc,
     ULONG buffer_count = desc ? desc->cBuffers : 0;
     UCHAR hash_buf[MAX_HASH_OUTPUT_BYTES];
     struct algorithm *alg = NULL;
-    ULONG secret_len = 0;
+    ULONG prepend_len = 0, append_len = 0, offset;
     UCHAR *derived_key;
     NTSTATUS status;
     ULONG i;
@@ -2721,12 +2721,13 @@ static NTSTATUS derive_key_hash( struct secret *secret, BCryptBufferDesc *desc,
             alg = get_hash_alg( desc->pBuffers + i, FALSE );
             if (!alg) return STATUS_NOT_SUPPORTED;
         }
-        else if (desc->pBuffers[i].BufferType == KDF_SECRET_PREPEND) secret_len += desc->pBuffers[i].cbBuffer;
+        else if (desc->pBuffers[i].BufferType == KDF_SECRET_PREPEND) prepend_len += desc->pBuffers[i].cbBuffer;
+        else if (desc->pBuffers[i].BufferType == KDF_SECRET_APPEND) append_len += desc->pBuffers[i].cbBuffer;
         else FIXME( "buffer type %lu not supported\n", desc->pBuffers[i].BufferType );
     }
     if (!alg) alg = get_alg_object( BCRYPT_SHA1_ALG_HANDLE );
 
-    if (!(derived_key = malloc( derived_key_len + secret_len ))) return STATUS_NO_MEMORY;
+    if (!(derived_key = malloc( derived_key_len + prepend_len + append_len ))) return STATUS_NO_MEMORY;
 
     params.privkey    = secret->privkey;
     params.pubkey     = secret->pubkey;
@@ -2740,18 +2741,26 @@ static NTSTATUS derive_key_hash( struct secret *secret, BCryptBufferDesc *desc,
     }
     derived_key_len = *params.ret_len;
 
-    if (secret_len)
+    if (prepend_len || append_len)
     {
-        memmove( derived_key + secret_len, derived_key, derived_key_len );
+        memmove( derived_key + prepend_len, derived_key, derived_key_len );
 
-        secret_len = 0;
+        offset = 0;
         for (i = 0; i < buffer_count; i++)
         {
             if (desc->pBuffers[i].BufferType != KDF_SECRET_PREPEND) continue;
-            memcpy( derived_key + secret_len, desc->pBuffers[i].pvBuffer, desc->pBuffers[i].cbBuffer );
-            secret_len += desc->pBuffers[i].cbBuffer;
+            memcpy( derived_key + offset, desc->pBuffers[i].pvBuffer, desc->pBuffers[i].cbBuffer );
+            offset += desc->pBuffers[i].cbBuffer;
         }
-        derived_key_len += secret_len;
+
+        offset = prepend_len + derived_key_len;
+        for (i = 0; i < buffer_count; i++)
+        {
+            if (desc->pBuffers[i].BufferType != KDF_SECRET_APPEND) continue;
+            memcpy( derived_key + offset, desc->pBuffers[i].pvBuffer, desc->pBuffers[i].cbBuffer );
+            offset += desc->pBuffers[i].cbBuffer;
+        }
+        derived_key_len += prepend_len + append_len;
     }
 
     hash_len = builtin_algorithms[alg->id].hash_length;
