#include "lzma_wrapper.h"

#include <stdlib.h>
#include "LzmaDec.h"

static void *workshop_lzma_alloc(ISzAllocPtr allocator, size_t size) {
    (void)allocator;
    return malloc(size);
}

static void workshop_lzma_free(ISzAllocPtr allocator, void *address) {
    (void)allocator;
    free(address);
}

int workshop_lzma_decode(
    const uint8_t *source,
    size_t source_size,
    const uint8_t *properties,
    size_t properties_size,
    uint8_t *destination,
    size_t destination_capacity,
    size_t maximum_dictionary_size
) {
    if (source == NULL || properties == NULL || destination == NULL ||
        source_size == 0 || properties_size != LZMA_PROPS_SIZE ||
        destination_capacity == 0 || maximum_dictionary_size == 0) {
        return SZ_ERROR_PARAM;
    }

    CLzmaProps decoded_properties;
    SRes result = LzmaProps_Decode(&decoded_properties, properties, (unsigned)properties_size);
    if (result != SZ_OK) {
        return result;
    }
    if ((uint64_t)decoded_properties.dicSize > (uint64_t)maximum_dictionary_size) {
        return SZ_ERROR_UNSUPPORTED;
    }

    ISzAlloc allocator = { workshop_lzma_alloc, workshop_lzma_free };
    SizeT output_size = (SizeT)destination_capacity;
    SizeT input_size = (SizeT)source_size;
    ELzmaStatus status = LZMA_STATUS_NOT_SPECIFIED;

    result = LzmaDecode(
        destination,
        &output_size,
        source,
        &input_size,
        properties,
        (unsigned)properties_size,
        LZMA_FINISH_ANY,
        &status,
        &allocator
    );
    if (result != SZ_OK) {
        return result;
    }
    if (output_size != (SizeT)destination_capacity) {
        return SZ_ERROR_DATA;
    }
    return SZ_OK;
}
