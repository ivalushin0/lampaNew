#pragma once
#include <openssl/sha.h>
typedef SHA256_CTX br_sha256_context;
static inline void br_sha256_init(br_sha256_context*c){SHA256_Init(c);}
static inline void br_sha256_update(br_sha256_context*c,const void*d,size_t n){SHA256_Update(c,d,n);}
static inline void br_sha256_out(br_sha256_context*c,void*o){SHA256_Final((unsigned char*)o,c);}
