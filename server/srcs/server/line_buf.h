#ifndef LINE_BUF_H
#define LINE_BUF_H

#include <stddef.h>

#define LINE_BUF_CAP    4096

#define LINE_OK         1
#define LINE_NEED_MORE  0
#define LINE_TOO_LONG   -1

typedef struct s_line_buf
{
    char   data[LINE_BUF_CAP];
    size_t len;
} line_buf_t;

void line_buf_init(line_buf_t *lb);
int  line_buf_feed(line_buf_t *lb, const char *bytes, size_t n);
int  line_buf_next(line_buf_t *lb, char *out, size_t out_cap);

#endif /* LINE_BUF_H */
