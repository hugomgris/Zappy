#include "vendor/unity.h"
#include "log.h"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <signal.h>
#include <sys/time.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <openssl/ssl.h>
#include <openssl/err.h>

/* Link-seam stubs for log.c */
void log_msg(log_level level, const char *fmt, ...) { (void)level; (void)fmt; }
void log_net_connect(int fd, const char *remote_ip) { (void)fd; (void)remote_ip; }
void log_ws_frame_in(int fd, int opcode, size_t len, bool masked) { (void)fd; (void)opcode; (void)len; (void)masked; }
void log_ws_frame_out(int fd, int opcode, size_t len) { (void)fd; (void)opcode; (void)len; }
void log_ssl_handshake_start(int fd) { (void)fd; }
void log_ssl_handshake_done(int fd, long elapsed_us) { (void)fd; (void)elapsed_us; }
void log_ssl_handshake_fail(int fd, const char *reason) { (void)fd; (void)reason; }

#include "../../server/srcs/server/ssl_table.c"
#include "../../server/srcs/server/ssl_al.c"

static int g_accepted_fd = -1;
static int g_accept_count = 0;

static int test_accept_cb(int fd)
{
    g_accepted_fd = fd;
    g_accept_count++;
    return SUCCESS;
}

static int get_bound_port(int sockfd)
{
    struct sockaddr_in addr;
    socklen_t len = sizeof(addr);
    memset(&addr, 0, sizeof(addr));
    if (getsockname(sockfd, (struct sockaddr *)&addr, &len) == -1)
        return -1;
    return ntohs(addr.sin_port);
}

static int connect_loopback(int port)
{
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0)
        return -1;
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0)
    {
        close(fd);
        return -1;
    }
    return fd;
}

void setUp(void)
{
    g_accepted_fd = -1;
    g_accept_count = 0;
}

void tearDown(void)
{
    if (g_accepted_fd != -1)
    {
        ws_close(g_accepted_fd);
        g_accepted_fd = -1;
    }
    cleanup_ssl_al();
    ssl_table_free();
}

void test_accept_completes_tls_and_websocket_upgrade_synchronously(void)
{
    int srv = init_ssl_al("certs/cert.pem", "certs/key.pem", 0, test_accept_cb);
    TEST_ASSERT_TRUE(srv >= 0);
    set_server_socket(srv);

    int port = get_bound_port(srv);
    TEST_ASSERT_TRUE(port > 0);

    pid_t pid = fork();
    TEST_ASSERT_TRUE(pid >= 0);
    if (pid == 0)
    {
        int cfd = connect_loopback(port);
        if (cfd < 0) _exit(2);

        SSL_CTX *cctx = SSL_CTX_new(TLS_client_method());
        SSL *cssl = SSL_new(cctx);
        SSL_set_fd(cssl, cfd);
        if (SSL_connect(cssl) <= 0) _exit(3);

        const char *req =
            "GET / HTTP/1.1\r\n"
            "Host: localhost\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n"
            "Sec-WebSocket-Version: 13\r\n\r\n";
        SSL_write(cssl, req, (int)strlen(req));

        char resp[512] = {0};
        int n = SSL_read(cssl, resp, sizeof(resp) - 1);
        int ok = (n > 0 && strstr(resp, "101 Switching Protocols") != NULL);

        SSL_shutdown(cssl);
        SSL_free(cssl);
        SSL_CTX_free(cctx);
        close(cfd);
        _exit(ok ? 0 : 4);
    }

    /* One synchronous call does everything: TLS, HTTP upgrade and the accept callback */
    int client_fd = ssl_al_accept_client();
    int status = 0;
    waitpid(pid, &status, 0);

    TEST_ASSERT_TRUE(WIFEXITED(status));
    TEST_ASSERT_EQUAL_INT(0, WEXITSTATUS(status));
    TEST_ASSERT_TRUE(client_fd >= 0);
    TEST_ASSERT_EQUAL_INT(1, g_accept_count);
    TEST_ASSERT_EQUAL_INT(client_fd, g_accepted_fd);
    TEST_ASSERT_NOT_NULL(ssl_table_get(client_fd));
}

void test_accept_rejects_non_tls_garbage_cleanly(void)
{
    int srv = init_ssl_al("certs/cert.pem", "certs/key.pem", 0, test_accept_cb);
    TEST_ASSERT_TRUE(srv >= 0);
    set_server_socket(srv);

    int port = get_bound_port(srv);
    pid_t pid = fork();
    TEST_ASSERT_TRUE(pid >= 0);
    if (pid == 0)
    {
        int cfd = connect_loopback(port);
        if (cfd >= 0)
        {
            ssize_t w = write(cfd, "NOT_A_TLS_HELLO\r\n", 17);
            (void)w;
            close(cfd);
        }
        _exit(0);
    }

    int client_fd = ssl_al_accept_client();
    int status = 0;
    waitpid(pid, &status, 0);

    TEST_ASSERT_EQUAL_INT(ERROR, client_fd);
    TEST_ASSERT_EQUAL_INT(0, g_accept_count);
}

void test_accept_rejects_tls_without_websocket_key(void)
{
    int srv = init_ssl_al("certs/cert.pem", "certs/key.pem", 0, test_accept_cb);
    TEST_ASSERT_TRUE(srv >= 0);
    set_server_socket(srv);

    int port = get_bound_port(srv);
    pid_t pid = fork();
    TEST_ASSERT_TRUE(pid >= 0);
    if (pid == 0)
    {
        int cfd = connect_loopback(port);
        if (cfd < 0) _exit(2);
        SSL_CTX *cctx = SSL_CTX_new(TLS_client_method());
        SSL *cssl = SSL_new(cctx);
        SSL_set_fd(cssl, cfd);
        if (SSL_connect(cssl) > 0)
        {
            const char *bad_req = "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n";
            SSL_write(cssl, bad_req, (int)strlen(bad_req));
            char drain[64];
            (void)SSL_read(cssl, drain, sizeof(drain));
        }
        SSL_free(cssl);
        SSL_CTX_free(cctx);
        close(cfd);
        _exit(0);
    }

    int client_fd = ssl_al_accept_client();
    int status = 0;
    waitpid(pid, &status, 0);

    TEST_ASSERT_EQUAL_INT(ERROR, client_fd);
    TEST_ASSERT_EQUAL_INT(0, g_accept_count);
}

void test_accept_gives_up_on_a_client_that_goes_silent(void)
{
    int srv = init_ssl_al("certs/cert.pem", "certs/key.pem", 0, test_accept_cb);
    TEST_ASSERT_TRUE(srv >= 0);
    set_server_socket(srv);

    int port = get_bound_port(srv);
    pid_t pid = fork();
    TEST_ASSERT_TRUE(pid >= 0);
    if (pid == 0)
    {
        int cfd = connect_loopback(port);
        sleep(4);                       /* connected, then says nothing */
        if (cfd >= 0)
            close(cfd);
        _exit(0);
    }

    struct timeval t0, t1;
    gettimeofday(&t0, NULL);
    int client_fd = ssl_al_accept_client();
    gettimeofday(&t1, NULL);
    kill(pid, SIGKILL);
    waitpid(pid, NULL, 0);

    double took = (t1.tv_sec - t0.tv_sec) + (t1.tv_usec - t0.tv_usec) / 1e6;
    TEST_ASSERT_EQUAL_INT(ERROR, client_fd);
    TEST_ASSERT_EQUAL_INT(0, g_accept_count);
    TEST_ASSERT_TRUE_MESSAGE(took < 3.0, "accept blocked on a silent client: the game thread would freeze");
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_accept_completes_tls_and_websocket_upgrade_synchronously);
    RUN_TEST(test_accept_rejects_non_tls_garbage_cleanly);
    RUN_TEST(test_accept_rejects_tls_without_websocket_key);
    RUN_TEST(test_accept_gives_up_on_a_client_that_goes_silent);
    return UNITY_END();
}
