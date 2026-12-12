#include "vendor/unity.h"
#include <sys/socket.h>
#include <string.h>
#include <unistd.h>

/* ---- Recording link-seam stubs for the WSS layer ---- */
static int g_ws_send_calls = 0;
static int g_ws_read_calls = 0;
static int g_ws_close_calls = 0;
static int g_last_ws_fd = -1;

int ws_send(int fd, const void *buf, size_t len, int flags)
{
    (void)buf; (void)flags;
    g_ws_send_calls++;
    g_last_ws_fd = fd;
    return (int)len;
}

int ws_read(int fd, void *buf, size_t bufsize, int flags)
{
    const char *msg = "from-wss";
    size_t n = strlen(msg);
    (void)flags;
    g_ws_read_calls++;
    g_last_ws_fd = fd;
    if (n > bufsize)
        n = bufsize;
    memcpy(buf, msg, n);
    return (int)n;
}

int ws_close(int fd)
{
    g_ws_close_calls++;
    g_last_ws_fd = fd;
    return 0;
}

#include "../../server/srcs/server/conn.c"

void setUp(void)
{
    conn_reset();
    g_ws_send_calls = 0;
    g_ws_read_calls = 0;
    g_ws_close_calls = 0;
    g_last_ws_fd = -1;
}

void tearDown(void)
{
    conn_reset();
}

void test_wss_connection_dispatches_to_ws_layer(void)
{
    char buf[32];
    memset(buf, 0, sizeof(buf));

    TEST_ASSERT_EQUAL_INT(SUCCESS, conn_register(42, CONN_KIND_WSS));
    TEST_ASSERT_EQUAL_INT(CONN_KIND_WSS, conn_get_kind(42));

    TEST_ASSERT_EQUAL_INT(5, conn_send(42, "hello", 5));
    TEST_ASSERT_EQUAL_INT(1, g_ws_send_calls);
    TEST_ASSERT_EQUAL_INT(42, g_last_ws_fd);

    TEST_ASSERT_EQUAL_INT(8, conn_recv(42, buf, sizeof(buf) - 1));
    TEST_ASSERT_EQUAL_INT(1, g_ws_read_calls);
    TEST_ASSERT_EQUAL_STRING("from-wss", buf);

    TEST_ASSERT_EQUAL_INT(SUCCESS, conn_close(42));
    TEST_ASSERT_EQUAL_INT(1, g_ws_close_calls);
    TEST_ASSERT_EQUAL_INT(CONN_KIND_NONE, conn_get_kind(42));
}

void test_plain_connection_uses_raw_socket_without_touching_ws_layer(void)
{
    int sv[2];
    char buf[32];
    memset(buf, 0, sizeof(buf));

    TEST_ASSERT_EQUAL_INT(0, socketpair(AF_UNIX, SOCK_STREAM, 0, sv));
    TEST_ASSERT_EQUAL_INT(SUCCESS, conn_register(sv[0], CONN_KIND_PLAIN));
    TEST_ASSERT_EQUAL_INT(SUCCESS, conn_register(sv[1], CONN_KIND_PLAIN));

    TEST_ASSERT_EQUAL_INT(10, conn_send(sv[0], "BIENVENUE\n", 10));
    TEST_ASSERT_EQUAL_INT(10, conn_recv(sv[1], buf, sizeof(buf) - 1));
    TEST_ASSERT_EQUAL_STRING("BIENVENUE\n", buf);

    TEST_ASSERT_EQUAL_INT(SUCCESS, conn_close(sv[0]));
    TEST_ASSERT_EQUAL_INT(SUCCESS, conn_close(sv[1]));

    /* Plain sockets must NEVER touch the WebSocket layer */
    TEST_ASSERT_EQUAL_INT(0, g_ws_send_calls);
    TEST_ASSERT_EQUAL_INT(0, g_ws_read_calls);
    TEST_ASSERT_EQUAL_INT(0, g_ws_close_calls);
    TEST_ASSERT_EQUAL_INT(CONN_KIND_NONE, conn_get_kind(sv[0]));
    TEST_ASSERT_EQUAL_INT(CONN_KIND_NONE, conn_get_kind(sv[1]));
}

void test_unregistered_fd_returns_error(void)
{
    char buf[16];
    TEST_ASSERT_EQUAL_INT(CONN_KIND_NONE, conn_get_kind(77));
    TEST_ASSERT_EQUAL_INT(ERROR, conn_send(77, "x", 1));
    TEST_ASSERT_EQUAL_INT(ERROR, conn_recv(77, buf, sizeof(buf)));
    TEST_ASSERT_EQUAL_INT(ERROR, conn_close(77));
    TEST_ASSERT_EQUAL_INT(0, g_ws_send_calls);
    TEST_ASSERT_EQUAL_INT(0, g_ws_read_calls);
    TEST_ASSERT_EQUAL_INT(0, g_ws_close_calls);
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_wss_connection_dispatches_to_ws_layer);
    RUN_TEST(test_plain_connection_uses_raw_socket_without_touching_ws_layer);
    RUN_TEST(test_unregistered_fd_returns_error);
    return UNITY_END();
}
