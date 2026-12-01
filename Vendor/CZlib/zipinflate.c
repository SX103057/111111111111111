#include "zipinflate.h"

#include <limits.h>
#include <string.h>
#include <zlib.h>

int workshop_zip_inflate_raw(
    const uint8_t *input,
    size_t input_size,
    uint8_t *output,
    size_t output_size
) {
    if (input == NULL || output == NULL || input_size == 0 || output_size == 0) {
        return Z_STREAM_ERROR;
    }
    if (input_size > UINT_MAX || output_size > UINT_MAX) {
        return Z_MEM_ERROR;
    }

    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    stream.next_in = (Bytef *)input;
    stream.avail_in = (uInt)input_size;
    stream.next_out = output;
    stream.avail_out = (uInt)output_size;

    int init_result = inflateInit2(&stream, -MAX_WBITS);
    if (init_result != Z_OK) {
        return init_result;
    }

    int inflate_result = inflate(&stream, Z_FINISH);
    int end_result = inflateEnd(&stream);

    if (inflate_result != Z_STREAM_END) {
        return inflate_result;
    }
    if (stream.total_in != input_size || stream.total_out != output_size) {
        return Z_DATA_ERROR;
    }
    return end_result == Z_OK ? Z_OK : end_result;
}

int workshop_gzip_inflate(
    const uint8_t *input,
    size_t input_size,
    uint8_t *output,
    size_t output_size
) {
    if (input == NULL || output == NULL || input_size == 0 || output_size == 0) {
        return Z_STREAM_ERROR;
    }
    if (input_size > UINT_MAX || output_size > UINT_MAX) {
        return Z_MEM_ERROR;
    }

    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    stream.next_in = (Bytef *)input;
    stream.avail_in = (uInt)input_size;
    stream.next_out = output;
    stream.avail_out = (uInt)output_size;

    int init_result = inflateInit2(&stream, MAX_WBITS + 16);
    if (init_result != Z_OK) {
        return init_result;
    }

    int inflate_result = inflate(&stream, Z_FINISH);
    int end_result = inflateEnd(&stream);

    if (inflate_result != Z_STREAM_END) {
        return inflate_result;
    }
    if (stream.total_in != input_size || stream.total_out != output_size) {
        return Z_DATA_ERROR;
    }
    return end_result == Z_OK ? Z_OK : end_result;
}
