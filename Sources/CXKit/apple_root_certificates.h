#ifndef XTOOL_APPLE_ROOT_CERTIFICATES_H
#define XTOOL_APPLE_ROOT_CERTIFICATES_H

#include <openssl/x509_vfy.h>

/// Returns a new store containing only Apple's documented private PKI roots.
/// The caller owns the returned store.
X509_STORE *xtool_create_apple_root_store(void);

/// Returns 1 only for Apple's dedicated iOS provisioning-profile signer.
int xtool_is_apple_provisioning_profile_signer(X509 *certificate);

#endif
