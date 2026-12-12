#ifndef CONN_H
#define CONN_H

#include <stddef.h>

typedef enum
{
    CONN_KIND_NONE = 0,
    CONN_KIND_PLAIN,
    CONN_KIND_WSS
} conn_kind_t;

void        conn_reset(void);
int         conn_register(int fd, conn_kind_t kind);
conn_kind_t conn_get_kind(int fd);

int         conn_send(int fd, const void *buf, size_t len);
int         conn_recv(int fd, void *buf, size_t len);
int         conn_close(int fd);

#endif /* CONN_H */
