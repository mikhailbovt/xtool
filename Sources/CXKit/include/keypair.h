#ifndef XTOOL_KEYPAIR_H
#define XTOOL_KEYPAIR_H

#include <stddef.h>

/// Returns 1 for a match, 0 for a mismatch, and -1 when either input cannot be parsed.
int certificate_matches_private_key(
    const void *certificate_der,
    size_t certificate_der_length,
    const void *private_key_pem,
    size_t private_key_pem_length
);

#endif
