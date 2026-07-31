//
//  mobileprovision_utils.h
//  XKit
//
//  Created by Kabir Oberai on 05/07/19.
//  Copyright © 2019 Kabir Oberai. All rights reserved.
//

#ifndef mobileprovision_h
#define mobileprovision_h

#include <stdio.h>

#pragma clang assume_nonnull begin

typedef struct mobileprovision *mobileprovision_t;

// MARK: - Lifecycle

/// create a profile from the given data
_Nullable mobileprovision_t mobileprovision_create_from_data(const void *data, size_t len);

/// free `profile`
void mobileprovision_free(mobileprovision_t profile);

// MARK: - Operations

void * _Nullable mobileprovision_copy_data(mobileprovision_t profile, size_t *len);

/// Returns an owned copy of the embedded plist without authenticating the CMS
/// signer. The caller owns `data` and must release it with free.
int mobileprovision_copy_digest(
    mobileprovision_t profile,
    void * _Nullable * _Nonnull data,
    size_t * _Nonnull len
);

/// Verifies the CMS signature and certificate chain against Apple's pinned
/// private PKI roots and dedicated provisioning-profile signer identity, then
/// returns an owned copy of the embedded plist.
/// Returns 1 on success, 0 when verification fails, and -1 for malformed input
/// or allocation failure. The caller owns `data` and must release it with free.
int mobileprovision_copy_verified_digest(
    mobileprovision_t profile,
    void * _Nullable * _Nonnull data,
    size_t * _Nonnull len
);

#pragma clang assume_nonnull end

#endif /* mobileprovision_h */
