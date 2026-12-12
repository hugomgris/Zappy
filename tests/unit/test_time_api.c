#include "vendor/unity.h"
#include "time_api.h"
#include "log.h"
#include <stdarg.h>
#include <string.h>

/* Link-seam stubs for log.c */
void log_msg(log_level level, const char *fmt, ...)
{
    (void)level;
    (void)fmt;
}

void log_time_paused(uint64_t current_units)
{
    (void)current_units;
}

void log_time_resumed(uint64_t current_units, long paused_duration_ms)
{
    (void)current_units;
    (void)paused_duration_ms;
}

void log_time_tick(uint64_t old_units, uint64_t new_units)
{
    (void)old_units;
    (void)new_units;
}

#include "../../server/srcs/time_api/time_api.c"

static time_api *api;

void setUp(void)
{
    api = time_api_init(100);
    TEST_ASSERT_NOT_NULL(api);
}

void tearDown(void)
{
    time_api_free(api);
    api = NULL;
}

void test_init_starts_paused_at_zero(void)
{
    TEST_ASSERT_EQUAL_INT(100, api->t);
    TEST_ASSERT_EQUAL_UINT64(0, api->current_time_units);
    TEST_ASSERT_TRUE(api->start_time_ms > 0);
    TEST_ASSERT_EQUAL_INT64(api->start_time_ms, api->paused_ms);
    TEST_ASSERT_EQUAL_UINT64(0, time_get_current_time_units(api));
}

void test_units_advance_when_running_and_freeze_when_paused(void)
{
    time_api_run(api);
    TEST_ASSERT_EQUAL_INT64(0, api->paused_ms);

    /* Simulate 250 ms elapsed at t = 100 -> 25 time units. The real clock keeps running while
     * the test executes, so allow a few units of slack: a loaded CI machine must not fail this. */
    api->start_time_ms = get_current_time_ms() - 250;
    TEST_ASSERT_EQUAL_INT(SUCCESS, time_api_update(api));
    TEST_ASSERT_UINT64_WITHIN(5, 25, api->current_time_units);

    /* Pause freezes the unit count even if start_time_ms is shifted further back.
     * Compare with the value we actually had at pause time, not with a magic number. */
    uint64_t at_pause = api->current_time_units;
    time_api_pause(api);
    TEST_ASSERT_TRUE(api->paused_ms > 0);
    api->start_time_ms -= 5000;
    TEST_ASSERT_EQUAL_INT(SUCCESS, time_api_update(api));
    TEST_ASSERT_EQUAL_UINT64(at_pause, time_get_current_time_units(api));
}

void test_update_t_rejects_non_positive_values(void)
{
    TEST_ASSERT_EQUAL_INT(ERROR, time_api_update_t(api, 0));
    TEST_ASSERT_EQUAL_INT(ERROR, time_api_update_t(api, -10));
    TEST_ASSERT_EQUAL_INT(100, api->t);
}

void test_update_t_rebases_clock_without_jumping_backwards(void)
{
    time_api_run(api);
    /* Simulate 1000 ms elapsed at t = 100 -> 100 units */
    api->start_time_ms = get_current_time_ms() - 1000;
    uint64_t before = time_get_current_time_units(api);
    TEST_ASSERT_TRUE(before >= 100);

    /* Drop t sharply from 100 to 5. "Continuous" means the clock neither jumps back (the original
     * bug: units = elapsed * t / 1000 with an unchanged start time made the clock fall to ~5) nor
     * jumps forward: it must stay within a couple of units of where it was. */
    TEST_ASSERT_EQUAL_INT(SUCCESS, time_api_update_t(api, 5));
    TEST_ASSERT_EQUAL_INT(5, api->t);
    uint64_t after_drop = time_get_current_time_units(api);
    TEST_ASSERT_TRUE(after_drop >= before);
    TEST_ASSERT_UINT64_WITHIN(3, before, after_drop);

    /* Raise t from 5 to 200: same two-sided check. */
    TEST_ASSERT_EQUAL_INT(SUCCESS, time_api_update_t(api, 200));
    TEST_ASSERT_EQUAL_INT(200, api->t);
    uint64_t after_raise = time_get_current_time_units(api);
    TEST_ASSERT_TRUE(after_raise >= after_drop);
    TEST_ASSERT_UINT64_WITHIN(3, after_drop, after_raise);
}

static int g_call_order[4];
static int g_call_count;

static int record_cb(void *data, void *arg)
{
    (void)data;
    g_call_order[g_call_count++] = *(int *)arg;
    return 0;
}

void test_client_event_buffer_fifo_and_capacity(void)
{
    event_buffer buf;
    memset(&buf, 0, sizeof(buf));
    g_call_count = 0;

    int *a = malloc(sizeof(int));
    int *b = malloc(sizeof(int));
    *a = 10;
    *b = 20;

    TEST_ASSERT_EQUAL_INT(0, time_api_schedule_client_event(api, &buf, 5, record_cb, NULL, a));
    TEST_ASSERT_EQUAL_INT(0, time_api_schedule_client_event(api, &buf, 10, record_cb, NULL, b));
    TEST_ASSERT_EQUAL_INT(2, buf.count);

    /* At t=4 units, nothing is due */
    api->current_time_units = 4;
    time_api_process_client_events(api, &buf);
    TEST_ASSERT_EQUAL_INT(0, g_call_count);

    /* At t=5 units, first event fires */
    api->current_time_units = 5;
    time_api_process_client_events(api, &buf);
    TEST_ASSERT_EQUAL_INT(1, g_call_count);
    TEST_ASSERT_EQUAL_INT(10, g_call_order[0]);

    /* Second event has delay=10 chained after t=5 -> due at t=15, not t=14 */
    api->current_time_units = 14;
    time_api_process_client_events(api, &buf);
    TEST_ASSERT_EQUAL_INT(1, g_call_count);

    api->current_time_units = 15;
    time_api_process_client_events(api, &buf);
    TEST_ASSERT_EQUAL_INT(2, g_call_count);
    TEST_ASSERT_EQUAL_INT(20, g_call_order[1]);
    TEST_ASSERT_EQUAL_INT(0, buf.count);

    /* Fill buffer to MAX_EVENTS and verify overflow returns -1 */
    for (int i = 0; i < MAX_EVENTS; i++)
        TEST_ASSERT_EQUAL_INT(0, time_api_schedule_client_event(api, &buf, 1, NULL, NULL, NULL));
    TEST_ASSERT_EQUAL_INT(-1, time_api_schedule_client_event(api, &buf, 1, NULL, NULL, NULL));
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_init_starts_paused_at_zero);
    RUN_TEST(test_units_advance_when_running_and_freeze_when_paused);
    RUN_TEST(test_update_t_rejects_non_positive_values);
    RUN_TEST(test_update_t_rebases_clock_without_jumping_backwards);
    RUN_TEST(test_client_event_buffer_fifo_and_capacity);
    return UNITY_END();
}
