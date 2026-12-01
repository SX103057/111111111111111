#ifndef WORKSHOP_LZMA_WRAPPER_H
#define WORKSHOP_LZMA_WRAPPER_H

#include <stddef.h>
#include <stdint.h>

int workshop_lzma_decode(
    const uint8_t *source,
    size_t source_size,
    const uint8_t *properties,
    size_t properties_size,
    uint8_t *destination,
    size_t destination_capacity,
    size_t maximum_dictionary_size
);

#endif
