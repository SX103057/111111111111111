#ifndef WORKSHOP_ZIP_INFLATE_H
#define WORKSHOP_ZIP_INFLATE_H

#include <stddef.h>
#include <stdint.h>

int workshop_zip_inflate_raw(
    const uint8_t *input,
    size_t input_size,
    uint8_t *output,
    size_t output_size
);

#endif
int workshop_gzip_inflate(
    const uint8_t *input,
    size_t input_size,
    uint8_t *output,
    size_t output_size
);
