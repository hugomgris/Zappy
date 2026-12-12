#include "line_buf.h"
#include <string.h>

void line_buf_init(line_buf_t *lb)
{
    if (!lb)
        return;
    lb->len = 0;
}

int line_buf_feed(line_buf_t *lb, const char *bytes, size_t n)
{
    if (!lb || (!bytes && n > 0))
        return LINE_TOO_LONG;
    if (n > LINE_BUF_CAP || lb->len + n > LINE_BUF_CAP)
        return LINE_TOO_LONG;
    if (n > 0)
    {
        memcpy(lb->data + lb->len, bytes, n);
        lb->len += n;
    }
    return LINE_OK;
}

int line_buf_next(line_buf_t *lb, char *out, size_t out_cap)
{
    char  *nl;
    size_t line_len;
    size_t consumed;
    size_t remaining;

    if (!lb || !out || out_cap == 0)
        return LINE_TOO_LONG;

    nl = memchr(lb->data, '\n', lb->len);
    if (!nl)
        return LINE_NEED_MORE;

    line_len = (size_t)(nl - lb->data);
    consumed = line_len + 1;

    if (line_len > 0 && lb->data[line_len - 1] == '\r')
        line_len--;

    if (line_len + 1 > out_cap)
        return LINE_TOO_LONG;

    if (line_len > 0)
        memcpy(out, lb->data, line_len);
    out[line_len] = '\0';

    remaining = lb->len - consumed;
    if (remaining > 0)
        memmove(lb->data, lb->data + consumed, remaining);
    lb->len = remaining;

    return LINE_OK;
}
