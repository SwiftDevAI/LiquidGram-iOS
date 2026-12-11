#ifndef LGTLCore_h
#define LGTLCore_h

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Immutable MTProto TL constructor constants (stable across MTProto layers)
#define LG_TL_VECTOR                        0x1cb5c415U
#define LG_TL_MSG_CONTAINER                 0x73f1f8dcU
#define LG_TL_RPC_RESULT                    0xf35c6d01U
#define LG_TL_GZIP_PACKED                   0x3072cfa1U

#define LG_TL_UPDATE_DELETE_MESSAGES        0xa20db0e5U
#define LG_TL_UPDATE_DELETE_CHANNEL_MSGS    0xc32d5b12U
#define LG_TL_UPDATE_EDIT_MESSAGE           0xe40370a3U
#define LG_TL_UPDATE_EDIT_CHANNEL_MESSAGE   0x1b3f4df7U

typedef void (*LGDeletedMessagesCallback)(int64_t channel_id,
                                          const int32_t *msg_ids,
                                          size_t count,
                                          void *user_ctx);

typedef struct {
    uint8_t *data;          // Newly allocated buffer if modified == true (caller frees), else NULL
    size_t length;          // Length of output buffer
    bool modified;          // True if one or more delete updates were neutralized
    size_t neutralized_ids; // Total number of deleted message IDs intercepted
} LGTLRewriteResult;

/**
 * Scans a 4-byte aligned unpacked MTProto TL payload for updateDeleteMessages (#a20db0e5)
 * and updateDeleteChannelMessages (#c32d5b12).
 *
 * When found:
 *  1. Invokes `on_deleted(channel_id, ids, count, user_ctx)` with every deleted message ID.
 *  2. Rewrites `messages:Vector<int>` to an empty `Vector<int>` (count = 0) while keeping
 *     `channel_id`, `pts`, `pts_count`, and all surrounding TL structures 100% intact so
 *     TelegramCore's state sync advances PTS cleanly without deleting local Postbox messages.
 */
LGTLRewriteResult lg_tl_neutralize_deletes(const uint8_t *input,
                                           size_t length,
                                           LGDeletedMessagesCallback on_deleted,
                                           void *user_ctx);

/**
 * Fast check whether a TL payload contains updateEditMessage (#e40370a3)
 * or updateEditChannelMessage (#1b3f4df7).
 */
bool lg_tl_contains_edit_update(const uint8_t *input, size_t length);

#ifdef __cplusplus
}
#endif

#endif /* LGTLCore_h */
