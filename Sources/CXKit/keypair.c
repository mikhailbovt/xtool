#include <limits.h>
#include <openssl/bio.h>
#include <openssl/evp.h>
#include <openssl/pem.h>
#include <openssl/x509.h>
#include "keypair.h"

int certificate_matches_private_key(
    const void *certificate_der,
    size_t certificate_der_length,
    const void *private_key_pem,
    size_t private_key_pem_length
) {
    if (
        !certificate_der ||
        certificate_der_length == 0 ||
        !private_key_pem ||
        private_key_pem_length == 0 ||
        private_key_pem_length > INT_MAX
    ) {
        return -1;
    }

    const unsigned char *certificate_cursor = certificate_der;
    X509 *certificate = d2i_X509(NULL, &certificate_cursor, certificate_der_length);
    if (!certificate) {
        return -1;
    }

    BIO *private_key_bio = BIO_new_mem_buf(private_key_pem, (int)private_key_pem_length);
    if (!private_key_bio) {
        X509_free(certificate);
        return -1;
    }

    EVP_PKEY *private_key = PEM_read_bio_PrivateKey(private_key_bio, NULL, NULL, NULL);
    EVP_PKEY *public_key = X509_get_pubkey(certificate);
    int result = -1;
    if (private_key && public_key) {
        int comparison = EVP_PKEY_eq(public_key, private_key);
        result = comparison == 1 ? 1 : comparison == 0 ? 0 : -1;
    }

    EVP_PKEY_free(public_key);
    EVP_PKEY_free(private_key);
    BIO_free(private_key_bio);
    X509_free(certificate);
    return result;
}
