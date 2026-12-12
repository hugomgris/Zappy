#include "conn.h"
#include "ssl_al.h"
#include <error_codes.h>
#include <string.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <unistd.h>

static conn_kind_t m_conn_kinds[FD_SETSIZE];

void conn_reset(void)
{
    memset(m_conn_kinds, 0, sizeof(m_conn_kinds));
}

int conn_register(int fd, conn_kind_t kind)
{
    if (fd < 0 || fd >= FD_SETSIZE)
        return ERROR;
    m_conn_kinds[fd] = kind;
    return SUCCESS;
}

conn_kind_t conn_get_kind(int fd)
{
    if (fd < 0 || fd >= FD_SETSIZE)
        return CONN_KIND_NONE;
    return m_conn_kinds[fd];
}

int conn_send(int fd, const void *buf, size_t len)
{
    switch (conn_get_kind(fd))
    {
        case CONN_KIND_WSS:
#ifdef USE_SSL
            return ws_send(fd, buf, len, 0);
#else
            return ERROR;
#endif
        case CONN_KIND_PLAIN:
            return (int)send(fd, buf, len, 0);
        default:
            return ERROR;
    }
}

int conn_recv(int fd, void *buf, size_t len)
{
    switch (conn_get_kind(fd))
    {
        case CONN_KIND_WSS:
#ifdef USE_SSL
            return ws_read(fd, buf, len, 0);
#else
            return ERROR;
#endif
        case CONN_KIND_PLAIN:
            return (int)recv(fd, buf, len, 0);
        default:
            return ERROR;
    }
}

int conn_close(int fd)
{
    conn_kind_t kind = conn_get_kind(fd);

    if (kind == CONN_KIND_NONE)
        return ERROR;
    m_conn_kinds[fd] = CONN_KIND_NONE;

    if (kind == CONN_KIND_WSS)
    {
#ifdef USE_SSL
        return ws_close(fd);
#else
        return ERROR;
#endif
    }
    if (kind == CONN_KIND_PLAIN)
        return close(fd) == 0 ? SUCCESS : ERROR;
    return ERROR;
}
