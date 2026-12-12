#include "vendor/unity.h"
#include <stdlib.h>
#include <string.h>

#include "../../server/srcs/server/line_buf.c"

static line_buf_t g_lb;

void setUp(void)
{
    line_buf_init(&g_lb);
}

void tearDown(void)
{
}

void test_single_complete_line(void)
{
    char out[64];

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_feed(&g_lb, "avance\n", 7));
    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_next(&g_lb, out, sizeof(out)));
    TEST_ASSERT_EQUAL_STRING("avance", out);
    TEST_ASSERT_EQUAL_INT(LINE_NEED_MORE, line_buf_next(&g_lb, out, sizeof(out)));
}

void test_split_line_across_multiple_feeds(void)
{
    char out[64];

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_feed(&g_lb, "broad", 5));
    TEST_ASSERT_EQUAL_INT(LINE_NEED_MORE, line_buf_next(&g_lb, out, sizeof(out)));

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_feed(&g_lb, "cast hello ", 11));
    TEST_ASSERT_EQUAL_INT(LINE_NEED_MORE, line_buf_next(&g_lb, out, sizeof(out)));

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_feed(&g_lb, "world\n", 6));
    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_next(&g_lb, out, sizeof(out)));
    TEST_ASSERT_EQUAL_STRING("broadcast hello world", out);
    TEST_ASSERT_EQUAL_INT(LINE_NEED_MORE, line_buf_next(&g_lb, out, sizeof(out)));
}

void test_multiple_lines_in_one_read(void)
{
    char out[64];
    const char *burst = "avance\ndroite\ngauche\npartial";

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_feed(&g_lb, burst, strlen(burst)));

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_next(&g_lb, out, sizeof(out)));
    TEST_ASSERT_EQUAL_STRING("avance", out);

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_next(&g_lb, out, sizeof(out)));
    TEST_ASSERT_EQUAL_STRING("droite", out);

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_next(&g_lb, out, sizeof(out)));
    TEST_ASSERT_EQUAL_STRING("gauche", out);

    TEST_ASSERT_EQUAL_INT(LINE_NEED_MORE, line_buf_next(&g_lb, out, sizeof(out)));

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_feed(&g_lb, "_end\n", 5));
    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_next(&g_lb, out, sizeof(out)));
    TEST_ASSERT_EQUAL_STRING("partial_end", out);
}

void test_crlf_and_empty_lines(void)
{
    char out[64];
    const char *input = "team1\r\n\r\n\nvoir\r\n";

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_feed(&g_lb, input, strlen(input)));

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_next(&g_lb, out, sizeof(out)));
    TEST_ASSERT_EQUAL_STRING("team1", out);

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_next(&g_lb, out, sizeof(out)));
    TEST_ASSERT_EQUAL_STRING("", out);

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_next(&g_lb, out, sizeof(out)));
    TEST_ASSERT_EQUAL_STRING("", out);

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_next(&g_lb, out, sizeof(out)));
    TEST_ASSERT_EQUAL_STRING("voir", out);

    TEST_ASSERT_EQUAL_INT(LINE_NEED_MORE, line_buf_next(&g_lb, out, sizeof(out)));
}

void test_overlong_feed_returns_error(void)
{
    char big[LINE_BUF_CAP + 16];
    memset(big, 'A', sizeof(big));

    TEST_ASSERT_EQUAL_INT(LINE_TOO_LONG, line_buf_feed(&g_lb, big, sizeof(big)));
}

void test_overlong_line_for_output_buffer_returns_error(void)
{
    char small_out[5];

    TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_feed(&g_lb, "inventaire\n", 11));
    TEST_ASSERT_EQUAL_INT(LINE_TOO_LONG, line_buf_next(&g_lb, small_out, sizeof(small_out)));
}

void test_randomised_chunking_preserves_all_lines(void)
{
    static const char *expected[] = {
        "BIENVENUE",
        "team1",
        "avance",
        "droite",
        "gauche",
        "voir",
        "inventaire",
        "prend nourriture",
        "pose linemate",
        "broadcast hello, world! 12345",
        "incantation",
        "fork",
        "connect_nbr",
        ""
    };
    const size_t n_lines = sizeof(expected) / sizeof(expected[0]);
    char stream[2048];
    size_t stream_len = 0;

    for (size_t i = 0; i < n_lines; i++)
    {
        size_t l = strlen(expected[i]);
        memcpy(stream + stream_len, expected[i], l);
        stream_len += l;
        if (i % 2 == 0)
            stream[stream_len++] = '\r';
        stream[stream_len++] = '\n';
    }

    /* Deterministic PRNG so failures are reproducible */
    srand(42);
    for (int trial = 0; trial < 50; trial++)
    {
        line_buf_init(&g_lb);
        size_t offset = 0;
        size_t got = 0;
        char out[128];

        while (offset < stream_len)
        {
            size_t chunk = (size_t)(rand() % 13) + 1;
            if (offset + chunk > stream_len)
                chunk = stream_len - offset;

            TEST_ASSERT_EQUAL_INT(LINE_OK, line_buf_feed(&g_lb, stream + offset, chunk));
            offset += chunk;

            int st;
            while ((st = line_buf_next(&g_lb, out, sizeof(out))) == LINE_OK)
            {
                TEST_ASSERT_TRUE(got < n_lines);
                TEST_ASSERT_EQUAL_STRING(expected[got], out);
                got++;
            }
            TEST_ASSERT_EQUAL_INT(LINE_NEED_MORE, st);
        }
        TEST_ASSERT_EQUAL_UINT(n_lines, got);
    }
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_single_complete_line);
    RUN_TEST(test_split_line_across_multiple_feeds);
    RUN_TEST(test_multiple_lines_in_one_read);
    RUN_TEST(test_crlf_and_empty_lines);
    RUN_TEST(test_overlong_feed_returns_error);
    RUN_TEST(test_overlong_line_for_output_buffer_returns_error);
    RUN_TEST(test_randomised_chunking_preserves_all_lines);
    return UNITY_END();
}
