#include "LGTLCore.h"
#include <stdlib.h>
#include <string.h>

static inline uint32_t lg_read_u32_le(const uint8_t *p) {
    return (uint32_t)p[0]
         | ((uint32_t)p[1] << 8)
         | ((uint32_t)p[2] << 16)
         | ((uint32_t)p[3] << 24);
}

static inline int32_t lg_read_i32_le(const uint8_t *p) {
    return (int32_t)lg_read_u32_le(p);
}

static inline int64_t lg_read_i64_le(const uint8_t *p) {
    uint64_t lo = lg_read_u32_le(p);
    uint64_t hi = lg_read_u32_le(p + 4);
    return (int64_t)(lo | (hi << 32));
}

static inline void lg_write_u32_le(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFF);
    p[1] = (uint8_t)((v >> 8) & 0xFF);
    p[2] = (uint8_t)((v >> 16) & 0xFF);
    p[3] = (uint8_t)((v >> 24) & 0xFF);
}

static bool lg_validate_msg_ids_and_pts(const uint8_t *vec_items_ptr,
                                        int32_t count,
                                        size_t remaining_bytes) {
    if (count <= 0 || count > 4096) {
        return false;
    }
    // Need count * 4 bytes for msg_ids + 8 bytes for pts & pts_count
    size_t needed = (size_t)count * 4U + 8U;
    if (remaining_bytes < needed) {
        return false;
    }
    for (int32_t i = 0; i < count; i++) {
        int32_t mid = lg_read_i32_le(vec_items_ptr + (size_t)i * 4U);
        if (mid <= 0) {
            return false;
        }
    }
    int32_t pts = lg_read_i32_le(vec_items_ptr + (size_t)count * 4U);
    int32_t pts_count = lg_read_i32_le(vec_items_ptr + (size_t)count * 4U + 4U);
    if (pts < 0 || pts_count < 0 || pts_count > count * 4 + 64) {
        return false;
    }
    return true;
}

LGTLRewriteResult lg_tl_neutralize_deletes(const uint8_t *input,
                                           size_t length,
                                           LGDeletedMessagesCallback on_deleted,
                                           void *user_ctx) {
    LGTLRewriteResult res = { NULL, length, false, 0 };
    if (input == NULL || length < 20 || (length % 4) != 0) {
        return res;
    }

    // Do not mutate outer transport envelopes that embed explicit byte-length headers
    // (MTProto unwraps each inner sub-message separately via unwrapMessage:).
    uint32_t top_magic = lg_read_u32_le(input);
    if (top_magic == LG_TL_MSG_CONTAINER ||
        top_magic == LG_TL_RPC_RESULT ||
        top_magic == LG_TL_GZIP_PACKED) {
        return res;
    }

    uint8_t *out_buf = NULL;
    size_t out_pos = 0;
    size_t last_copied_offset = 0;

    size_t offset = 0;
    while (offset + 20 <= length) {
        uint32_t word = lg_read_u32_le(input + offset);

        // Case 1: updateDeleteMessages#a20db0e5 messages:Vector<int> pts:int pts_count:int
        if (word == LG_TL_UPDATE_DELETE_MESSAGES) {
            uint32_t vec_magic = lg_read_u32_le(input + offset + 4);
            int32_t count = lg_read_i32_le(input + offset + 8);
            if (vec_magic == LG_TL_VECTOR &&
                lg_validate_msg_ids_and_pts(input + offset + 12, count, length - (offset + 12))) {

                int32_t *ids = (int32_t *)malloc((size_t)count * sizeof(int32_t));
                if (ids) {
                    for (int32_t k = 0; k < count; k++) {
                        ids[k] = lg_read_i32_le(input + offset + 12 + (size_t)k * 4U);
                    }
                    if (on_deleted) {
                        on_deleted(0, ids, (size_t)count, user_ctx);
                    }
                    free(ids);
                }

                if (!out_buf) {
                    out_buf = (uint8_t *)malloc(length);
                    if (!out_buf) return res;
                }

                // Copy everything up to `count` field (+8), then write count = 0, then skip msg_ids
                size_t prefix_len = (offset + 8) - last_copied_offset;
                memcpy(out_buf + out_pos, input + last_copied_offset, prefix_len);
                out_pos += prefix_len;

                lg_write_u32_le(out_buf + out_pos, 0);
                out_pos += 4;

                res.modified = true;
                res.neutralized_ids += (size_t)count;

                size_t ids_bytes = (size_t)count * 4U;
                last_copied_offset = offset + 12 + ids_bytes; // Points directly at `pts`
                offset = last_copied_offset + 8;              // Advance past `pts` & `pts_count`
                continue;
            }
        }
        // Case 2: updateDeleteChannelMessages#c32d5b12 channel_id:long messages:Vector<int> pts:int pts_count:int
        else if (word == LG_TL_UPDATE_DELETE_CHANNEL_MSGS && (offset + 28 <= length)) {
            int64_t channel_id = lg_read_i64_le(input + offset + 4);
            uint32_t vec_magic = lg_read_u32_le(input + offset + 12);
            int32_t count = lg_read_i32_le(input + offset + 16);
            if (channel_id > 0 &&
                vec_magic == LG_TL_VECTOR &&
                lg_validate_msg_ids_and_pts(input + offset + 20, count, length - (offset + 20))) {

                int32_t *ids = (int32_t *)malloc((size_t)count * sizeof(int32_t));
                if (ids) {
                    for (int32_t k = 0; k < count; k++) {
                        ids[k] = lg_read_i32_le(input + offset + 20 + (size_t)k * 4U);
                    }
                    if (on_deleted) {
                        on_deleted(channel_id, ids, (size_t)count, user_ctx);
                    }
                    free(ids);
                }

                if (!out_buf) {
                    out_buf = (uint8_t *)malloc(length);
                    if (!out_buf) return res;
                }

                // Copy constructor + channel_id + vector_magic (+16), write count = 0, skip msg_ids
                size_t prefix_len = (offset + 16) - last_copied_offset;
                memcpy(out_buf + out_pos, input + last_copied_offset, prefix_len);
                out_pos += prefix_len;

                lg_write_u32_le(out_buf + out_pos, 0);
                out_pos += 4;

                res.modified = true;
                res.neutralized_ids += (size_t)count;

                size_t ids_bytes = (size_t)count * 4U;
                last_copied_offset = offset + 20 + ids_bytes; // Points directly at `pts`
                offset = last_copied_offset + 8;              // Advance past `pts` & `pts_count`
                continue;
            }
        }

        offset += 4;
    }

    if (res.modified && out_buf != NULL) {
        if (last_copied_offset < length) {
            size_t tail = length - last_copied_offset;
            memcpy(out_buf + out_pos, input + last_copied_offset, tail);
            out_pos += tail;
        }
        res.data = out_buf;
        res.length = out_pos;
    }

    return res;
}

bool lg_tl_contains_edit_update(const uint8_t *input, size_t length) {
    if (!input || length < 16 || (length % 4) != 0) return false;
    for (size_t offset = 0; offset + 4 <= length; offset += 4) {
        uint32_t word = lg_read_u32_le(input + offset);
        if (word == LG_TL_UPDATE_EDIT_MESSAGE || word == LG_TL_UPDATE_EDIT_CHANNEL_MESSAGE) {
            return true;
        }
    }
    return false;
}
