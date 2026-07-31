//
//  mobileprovision_utils.c
//  XKit
//
//  Created by Kabir Oberai on 05/07/19.
//  Copyright © 2019 Kabir Oberai. All rights reserved.
//

#include <stdlib.h>
#include <string.h>
#include <limits.h>
#include <openssl/pkcs7.h>
#include <openssl/bio.h>
#include <openssl/x509.h>
#include <openssl/x509_vfy.h>
#include "apple_root_certificates.h"
#include "mobileprovision.h"

struct mobileprovision {
    PKCS7 *raw;
};

static mobileprovision_t mobileprovision_create(PKCS7 *raw) {
    mobileprovision_t profile = malloc(sizeof(struct mobileprovision));
    if (!profile) return NULL;

    profile->raw = raw;
    return profile;
}

mobileprovision_t mobileprovision_create_from_data(const void *data, size_t len) {
    if (!data || len == 0 || len > LONG_MAX) return NULL;
    const unsigned char *cursor = data;
    PKCS7 *raw = d2i_PKCS7(NULL, &cursor, (long)len);
    if (!raw) return NULL;

    mobileprovision_t profile = mobileprovision_create(raw);
    if (!profile) PKCS7_free(raw);
    return profile;
}

void mobileprovision_free(mobileprovision_t profile) {
    PKCS7_free(profile->raw);
    free(profile);
}

void *mobileprovision_copy_data(mobileprovision_t profile, size_t *len) {
    if (!profile || !len) return NULL;
    *len = 0;
    unsigned char *data = NULL;
    int encoded_length = i2d_PKCS7(profile->raw, &data);
    if (encoded_length <= 0) return NULL;
    size_t data_len = (size_t)encoded_length;
    void *ret = malloc(data_len);

    if (!ret) {
        OPENSSL_free(data);
        return NULL;
    }

    memcpy(ret, data, data_len);
    OPENSSL_free(data);
    *len = data_len;
    return ret;
}

int mobileprovision_copy_digest(
    mobileprovision_t profile,
    void **data,
    size_t *len
) {
    if (!profile || !data || !len) return -1;
    *data = NULL;
    *len = 0;

    BIO *digest = PKCS7_dataDecode(profile->raw, NULL, NULL, NULL);
    if (!digest) return -1;

    char *digest_data = NULL;
    long digest_length = BIO_get_mem_data(digest, &digest_data);
    if (digest_length <= 0 || !digest_data) {
        BIO_free_all(digest);
        return -1;
    }

    void *copy = malloc((size_t)digest_length);
    if (!copy) {
        BIO_free_all(digest);
        return -1;
    }
    memcpy(copy, digest_data, (size_t)digest_length);
    BIO_free_all(digest);

    *data = copy;
    *len = (size_t)digest_length;
    return 1;
}

int mobileprovision_copy_verified_digest(
    mobileprovision_t profile,
    void **data,
    size_t *len
) {
    if (!profile || !data || !len) return -1;
    *data = NULL;
    *len = 0;

    STACK_OF(X509) *signers = PKCS7_get0_signers(profile->raw, NULL, 0);
    int has_expected_signer = signers &&
        sk_X509_num(signers) == 1 &&
        xtool_is_apple_provisioning_profile_signer(sk_X509_value(signers, 0));
    sk_X509_free(signers);
    if (!has_expected_signer) return 0;

    X509_STORE *store = xtool_create_apple_root_store();
    BIO *verified = BIO_new(BIO_s_mem());
    if (!store || !verified) {
        X509_STORE_free(store);
        BIO_free(verified);
        return -1;
    }

    int verification = PKCS7_verify(
        profile->raw,
        NULL,
        store,
        NULL,
        verified,
        PKCS7_BINARY
    );
    X509_STORE_free(store);
    if (verification != 1) {
        BIO_free(verified);
        return 0;
    }

    char *verified_data = NULL;
    long verified_length = BIO_get_mem_data(verified, &verified_data);
    if (verified_length <= 0 || !verified_data) {
        BIO_free(verified);
        return -1;
    }

    void *copy = malloc((size_t)verified_length);
    if (!copy) {
        BIO_free(verified);
        return -1;
    }
    memcpy(copy, verified_data, (size_t)verified_length);
    BIO_free(verified);

    *data = copy;
    *len = (size_t)verified_length;
    return 1;
}
