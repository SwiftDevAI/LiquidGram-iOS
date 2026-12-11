#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../Sources/Core/LGTLCore.h"

typedef struct {
    int64_t last_channel_id;
    int32_t captured_ids[32];
    size_t captured_count;
    size_t call_count;
} TestCaptureCtx;

static void on_deleted_cb(int64_t channel_id, const int32_t *msg_ids, size_t count, void *user_ctx) {
    TestCaptureCtx *ctx = (TestCaptureCtx *)user_ctx;
    ctx->last_channel_id = channel_id;
    ctx->call_count++;
    for (size_t i = 0; i < count && ctx->captured_count < 32; i++) {
        ctx->captured_ids[ctx->captured_count++] = msg_ids[i];
    }
}

static uint32_t read_u32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

int main(void) {
    // 1. Test updateShort#78d4dec1 wrapping updateDeleteMessages#a20db0e5 with 3 message IDs
    const uint32_t packet_common[] = {
        0x78d4dec1U,              // updateShort
        LG_TL_UPDATE_DELETE_MESSAGES,
        LG_TL_VECTOR,
        3U,                       // count = 3
        1042U, 1043U, 1099U,      // deleted msg_ids
        8500U,                    // pts = 8500 (MUST BE PRESERVED!)
        3U,                       // pts_count = 3 (MUST BE PRESERVED!)
        1765400000U               // date
    };

    TestCaptureCtx ctx1;
    memset(&ctx1, 0, sizeof(ctx1));

    LGTLRewriteResult r1 = lg_tl_neutralize_deletes(
        (const uint8_t *)packet_common, sizeof(packet_common), on_deleted_cb, &ctx1
    );

    assert(r1.modified == true);
    assert(r1.neutralized_ids == 3);
    assert(ctx1.call_count == 1);
    assert(ctx1.last_channel_id == 0);
    assert(ctx1.captured_count == 3);
    assert(ctx1.captured_ids[0] == 1042 && ctx1.captured_ids[1] == 1043 && ctx1.captured_ids[2] == 1099);

    // Output size shrunk by exactly 3 * 4 = 12 bytes, preserving pts=8500, pts_count=3, date=1765400000
    assert(r1.length == sizeof(packet_common) - 12);
    assert(read_u32(r1.data + 0)  == 0x78d4dec1U);
    assert(read_u32(r1.data + 4)  == LG_TL_UPDATE_DELETE_MESSAGES);
    assert(read_u32(r1.data + 8)  == LG_TL_VECTOR);
    assert(read_u32(r1.data + 12) == 0U);          // Vector count rewritten to 0!
    assert(read_u32(r1.data + 16) == 8500U);       // PTS intact!
    assert(read_u32(r1.data + 20) == 3U);          // PTS_COUNT intact!
    assert(read_u32(r1.data + 24) == 1765400000U); // Trailing date intact!

    // Idempotency check: re-running on already neutralized payload returns modified == false
    LGTLRewriteResult r1_again = lg_tl_neutralize_deletes(r1.data, r1.length, on_deleted_cb, &ctx1);
    assert(r1_again.modified == false);
    free(r1.data);

    // 2. Test updateDeleteChannelMessages#c32d5b12 inside updates#74ae4240
    const uint32_t packet_channel[] = {
        0x74ae4240U,              // updates#74ae4240
        LG_TL_VECTOR,
        1U,                       // 1 update
        LG_TL_UPDATE_DELETE_CHANNEL_MSGS,
        0x11223344U, 0x00000001U, // channel_id = 0x111223344 (4582404932)
        LG_TL_VECTOR,
        2U,                       // 2 deleted channel msg_ids
        501U, 502U,
        19200U,                   // channel pts
        2U,                       // channel pts_count
        LG_TL_VECTOR, 0U,         // users: []
        LG_TL_VECTOR, 0U,         // chats: []
        1765400123U,              // date
        0U                        // seq
    };

    TestCaptureCtx ctx2;
    memset(&ctx2, 0, sizeof(ctx2));
    LGTLRewriteResult r2 = lg_tl_neutralize_deletes(
        (const uint8_t *)packet_channel, sizeof(packet_channel), on_deleted_cb, &ctx2
    );

    assert(r2.modified == true);
    assert(r2.neutralized_ids == 2);
    assert(ctx2.last_channel_id == 0x0000000111223344LL);
    assert(ctx2.captured_ids[0] == 501 && ctx2.captured_ids[1] == 502);
    assert(r2.length == sizeof(packet_channel) - 8);
    assert(read_u32(r2.data + 28) == 0U);     // rewritten count = 0
    assert(read_u32(r2.data + 32) == 19200U); // channel pts preserved
    assert(read_u32(r2.data + 36) == 2U);     // channel pts_count preserved
    free(r2.data);

    // 3. Test msg_container#73f1f8dc outer envelope is never mutated directly
    const uint32_t container_env[] = {
        LG_TL_MSG_CONTAINER,
        1U,
        LG_TL_UPDATE_DELETE_MESSAGES,
        LG_TL_VECTOR,
        1U, 77U, 100U, 1U
    };
    LGTLRewriteResult r3 = lg_tl_neutralize_deletes(
        (const uint8_t *)container_env, sizeof(container_env), NULL, NULL
    );
    assert(r3.modified == false);

    // 4. Test edit update detection
    const uint32_t edit_pkt[] = { 0x78d4dec1U, LG_TL_UPDATE_EDIT_MESSAGE, 1U, 2U, 3U };
    assert(lg_tl_contains_edit_update((const uint8_t *)edit_pkt, sizeof(edit_pkt)) == true);

    printf("[PASS] All MTProto TL Anti-Delete & PTS-preservation tests passed!\n");
    return 0;
}
