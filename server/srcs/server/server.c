#include <stdio.h>
#include <cJSON.h>
#include <sys/select.h>
#include <signal.h>
#include <time.h>
#include <ft_malloc.h>
#include <error_codes.h>
#include <errno.h>
#include <ft_list.h>
#include "ssl_table.h"
#include "ssl_al.h"
#include "conn.h"
#include "line_buf.h"
#include <sys/socket.h>
#include <netinet/in.h>
#include <unistd.h>
#include "../game/game.h"
#include "../time_api/time_api.h"
#include "../log/log.h"

/* ------------------------------------------------------------------ */
/*  Defines                                                            */
/* ------------------------------------------------------------------ */

#define DEFAULT_SERVER_KEY "SOME_KEY"
static char m_server_auth_key[256] = DEFAULT_SERVER_KEY;
#define MAX_LOGIN_ROLES 3

/*
 * REMOVE_CLIENT – logs then tears down the fd.
 * game_kill_player is called first so the game layer can do a clean
 * "die" notification before the socket actually closes.
 */
#define REMOVE_CLIENT(fd)                                                   \
    do {                                                                    \
        FD_CLR(fd, &m_read_fds);                                           \
        log_net_disconnect((fd), "server-initiated remove");               \
        game_remove_observer(fd);                                           \
        game_kill_player(fd);                                               \
        if ((fd) >= 0 && (fd) < FD_SETSIZE) {                               \
            m_plain_states[(fd)] = PLAIN_STATE_NONE;                        \
            line_buf_init(&m_plain_bufs[(fd)]);                             \
        }                                                                   \
        conn_close(fd);                                                     \
    } while (0)

/* ------------------------------------------------------------------ */
/*  Types                                                              */
/* ------------------------------------------------------------------ */

typedef enum
{
    type_cmd = 0,
    type_login,
    type_observer,
    type_unknown
} client_message_type;

typedef struct
{
    client_message_type type;
    const char         *name;
} client_message;

typedef struct
{
    list_item_t item;
    int         fd;
} client_list_t;

typedef int (*client_message_handler)(int fd, cJSON *root);
typedef int (*login_handler)(int fd, cJSON *root);

/* ------------------------------------------------------------------ */
/*  Forward declarations                                               */
/* ------------------------------------------------------------------ */

static int m_handle_login(int fd, cJSON *root);
static int m_handle_cmd(int fd, cJSON *root);
static int m_handle_obs_event(int fd, cJSON *root);

static int m_handle_login_client(int fd, cJSON *root);
static int m_handle_login_admin(int fd, cJSON *root);
static int m_handle_login_observer(int fd, cJSON *root);

/* ------------------------------------------------------------------ */
/*  Dispatch tables                                                    */
/* ------------------------------------------------------------------ */

const client_message client_messages[] =
{
    {type_cmd, "cmd"},
    {type_login, "login"},
    {type_observer, "observer"},
    {type_unknown, "unknown"}
};

static client_message_handler m_handlers[type_unknown] =
{
    m_handle_cmd,
    m_handle_login,
    m_handle_obs_event
};

static const char *login_roles[MAX_LOGIN_ROLES] =
{
    "player",
    "admin",
    "observer"
};

static login_handler m_login_handlers[MAX_LOGIN_ROLES] =
{
    m_handle_login_client,
    m_handle_login_admin,
    m_handle_login_observer
};

/* ------------------------------------------------------------------ */
/*  State                                                              */
/* ------------------------------------------------------------------ */

typedef enum
{
    PLAIN_STATE_NONE = 0,
    PLAIN_STATE_AWAIT_TEAM,
    PLAIN_STATE_PLAYER,
    PLAIN_STATE_GRAPHIC
} plain_state_t;

static int          m_sock_server = -1;
static int          m_sock_plain  = -1;
static int          m_max_fd      = -1;
static fd_set       m_read_fds;
static client_list_t *m_clients   = NULL;
static line_buf_t    m_plain_bufs[FD_SETSIZE];
static plain_state_t m_plain_states[FD_SETSIZE];

/* ------------------------------------------------------------------ */
/*  Helpers                                                            */
/* ------------------------------------------------------------------ */

static client_message_type m_get_message_type(const char *str)
{
    size_t i;

    for (i = 0; i < sizeof(client_messages) / sizeof(client_messages[0]) - 1; ++i)
    {
        if (strcmp(client_messages[i].name, str) == 0)
            return client_messages[i].type;
    }
    return type_unknown;
}

/* ------------------------------------------------------------------ */
/*  Send helpers                                                       */
/* ------------------------------------------------------------------ */

static int m_send_plain_line(int fd, const char *line)
{
    log_net_send(fd, line);
    if (conn_send(fd, line, strlen(line)) == -1)
        return ERROR;
    return SUCCESS;
}

static int m_send_plain_json_response(int fd, cJSON *json)
{
    cJSON *cmd_item = cJSON_GetObjectItem(json, "cmd");
    const char *cmd = (cmd_item && cJSON_IsString(cmd_item)) ? cmd_item->valuestring : "";

    if (strcmp(cmd, "inventaire") == 0)
    {
        cJSON *inv = cJSON_GetObjectItem(json, "inventaire");
        char   buf[256];
        int    n;
        static const char *keys[7] = {
            "nourriture", "linemate", "deraumere",
            "sibur", "mendiane", "phiras", "thystame"
        };
        int vals[7] = {0, 0, 0, 0, 0, 0, 0};

        if (inv && cJSON_IsObject(inv))
        {
            for (int i = 0; i < 7; i++)
            {
                cJSON *v = cJSON_GetObjectItem(inv, keys[i]);
                if (v && cJSON_IsNumber(v))
                    vals[i] = v->valueint;
            }
        }
        n = snprintf(buf, sizeof(buf),
            "{nourriture %d, linemate %d, deraumere %d, sibur %d, mendiane %d, phiras %d, thystame %d}\n",
            vals[0], vals[1], vals[2], vals[3], vals[4], vals[5], vals[6]);
        if (n < 0 || (size_t)n >= sizeof(buf))
            return ERROR;
        return m_send_plain_line(fd, buf);
    }

    if (strcmp(cmd, "voir") == 0)
    {
        cJSON *vision = cJSON_GetObjectItem(json, "vision");
        size_t cap = 4096;
        size_t len = 0;
        char  *buf = malloc(cap);

        if (!buf)
            return ERROR;
        buf[len++] = '{';

        if (vision && cJSON_IsArray(vision))
        {
            int n_tiles = cJSON_GetArraySize(vision);
            for (int i = 0; i < n_tiles; i++)
            {
                cJSON *tile = cJSON_GetArrayItem(vision, i);
                if (i > 0)
                {
                    if (len + 3 >= cap) { cap *= 2; buf = realloc(buf, cap); }
                    buf[len++] = ',';
                    buf[len++] = ' ';
                }
                if (tile && cJSON_IsArray(tile))
                {
                    int n_items = cJSON_GetArraySize(tile);
                    for (int j = 0; j < n_items; j++)
                    {
                        cJSON *it = cJSON_GetArrayItem(tile, j);
                        if (!it || !cJSON_IsString(it))
                            continue;
                        size_t ilen = strlen(it->valuestring);
                        while (len + ilen + 4 >= cap) { cap *= 2; buf = realloc(buf, cap); }
                        if (j > 0)
                            buf[len++] = ' ';
                        memcpy(buf + len, it->valuestring, ilen);
                        len += ilen;
                    }
                }
            }
        }
        if (len + 3 >= cap) { cap += 4; buf = realloc(buf, cap); }
        buf[len++] = '}';
        buf[len++] = '\n';
        buf[len] = '\0';

        int ret = m_send_plain_line(fd, buf);
        free(buf);
        return ret;
    }

    return m_send_plain_line(fd, "ko\n");
}

int server_send_json(int fd, void *resp)
{
    cJSON *json = (cJSON *)resp;
    char  *out;

    if (conn_get_kind(fd) == CONN_KIND_PLAIN)
        return m_send_plain_json_response(fd, json);

    out = cJSON_PrintUnformatted(json);
    log_net_send(fd, out);
    conn_send(fd, out, strlen(out));
    free(out);
    return SUCCESS;
}

int server_send(int fd, char *msg)
{
    log_net_send(fd, msg);
    if (conn_send(fd, msg, strlen(msg)) == -1)
    {
        log_msg(LOG_LEVEL_ERROR,
            "[SERVER] send() failed for fd=%d: %s\n", fd, strerror(errno));
        return ERROR;
    }
    return SUCCESS;
}

/* ------------------------------------------------------------------ */
/*  Observer notification                                              */
/* ------------------------------------------------------------------ */

// HUGO WAS HERE
void m_server_notify_observers(int fd, cJSON *notification)
{
    int       i;
    char     *msg;
    observer **observers;
    observer  *o;

    observers = game_get_observers();
    if (!observers)
        return;

    /* Player ids and socket fds are different number spaces now: never print an fd as a
     * player id. Messages that do not belong to a player (observer login, errors) carry none. */
    int player_id = game_get_player_id_from_fd(fd);
    if (player_id >= 0)
        cJSON_AddNumberToObject(notification, "player_id", player_id);
    msg = cJSON_PrintUnformatted(notification);
    if (!msg)
        return;

    for (i = 0; observers[i]; i++)
    {
        o = observers[i];
        if (!o || o->is_graphic) continue;
        conn_send(o->socket_fd, msg, strlen(msg));
        log_msg(LOG_LEVEL_TRACE,
            "[SERVER][OBS_NOTIFY] observer_fd=%d player_fd=%d\n",
            o->socket_fd, fd);
    }
    free(msg);
}

void server_notify_observers_broadcast(cJSON *notification)
{
    int       i;
    char     *msg;
    observer **observers;
    observer  *o;

    observers = game_get_observers();
    if (!observers)
        return;

    msg = cJSON_PrintUnformatted(notification);
    if (!msg)
        return;

    for (i = 0; observers[i]; i++)
    {
        o = observers[i];
        if (!o || o->is_graphic) continue;
        conn_send(o->socket_fd, msg, strlen(msg));
    }
    free(msg);
}

/* ------------------------------------------------------------------ */
/*  JSON response builders                                             */
/* ------------------------------------------------------------------ */

int server_create_response_msg(int fd, char *cmd, char *arg, char *status)
{
    cJSON *response;
    char  *json;

    if (conn_get_kind(fd) == CONN_KIND_PLAIN)
    {
        if (cmd && strcmp(cmd, "message") == 0)
        {
            const char *k_str = status ? status : "0";
            const char *text  = arg ? arg : "";
            size_t      need  = strlen("message ") + strlen(k_str) + 1 + strlen(text) + 2;
            char       *line  = malloc(need);
            if (!line)
                return ERROR;
            snprintf(line, need, "message %s,%s\n", k_str, text);
            int ret = m_send_plain_line(fd, line);
            free(line);
            return ret;
        }
        if (cmd && strcmp(cmd, "event") == 0 && status)
        {
            if (strcmp(status, "incantation_start") == 0)
                return m_send_plain_line(fd, "elevation en cours\n");
            if (strcmp(status, "level_up") == 0)
            {
                client *c = NULL;
                int     lvl = 1;
                char    buf[64];
                if (m_game_get_client_from_fd(fd, &c) == SUCCESS && c && c->player)
                    lvl = c->player->level;
                snprintf(buf, sizeof(buf), "niveau actuel : %d\n", lvl);
                return m_send_plain_line(fd, buf);
            }
        }
        return SUCCESS;
    }

    response = cJSON_CreateObject();
    if (!response) return ERROR;

    cJSON_AddStringToObject(response, "type", cmd);
    if (arg)    cJSON_AddStringToObject(response, "arg",    arg);
    if (status) cJSON_AddStringToObject(response, "status", status);

    json = cJSON_PrintUnformatted(response);
    if (!json) { cJSON_Delete(response); return ERROR; }

    log_net_send(fd, json);
    conn_send(fd, json, strlen(json));

    cJSON_Delete(response);
    free(json);
    return SUCCESS;
}

int server_create_response_to_command(int fd, char *cmd, char *arg, char *status)
{
    cJSON *response;
    char  *json;

    response = cJSON_CreateObject();
    if (!response) return ERROR;

    cJSON_AddStringToObject(response, "type", "response");
    cJSON_AddStringToObject(response, "cmd",  cmd);
    if (arg)    cJSON_AddStringToObject(response, "arg",    arg);
    if (status) cJSON_AddStringToObject(response, "status", status);

    json = cJSON_PrintUnformatted(response);
    if (!json) { cJSON_Delete(response); return ERROR; }

    log_cmd_executed(fd, cmd, status);
    if (conn_get_kind(fd) == CONN_KIND_PLAIN)
    {
        char buf[128];
        if (cmd && strcmp(cmd, "connect_nbr") == 0 && arg)
        {
            snprintf(buf, sizeof(buf), "%s\n", arg);
            m_send_plain_line(fd, buf);
        }
        else if (cmd && strcmp(cmd, "deplacement") == 0 && status)
        {
            snprintf(buf, sizeof(buf), "deplacement: %s\n", status);
            m_send_plain_line(fd, buf);
        }
        else if (cmd && strcmp(cmd, "-") == 0 && arg && strcmp(arg, "die") == 0)
        {
            m_send_plain_line(fd, "mort\n");
        }
        else if (cmd && strcmp(cmd, "incantation") == 0)
        {
            if (status && strcmp(status, "in_progress") == 0)
                m_send_plain_line(fd, "elevation en cours\n");
            else if (!status || strcmp(status, "ok") != 0)
                m_send_plain_line(fd, "ko\n");
        }
        else if (status)
        {
            snprintf(buf, sizeof(buf), "%s\n", status);
            m_send_plain_line(fd, buf);
        }
        else
        {
            m_send_plain_line(fd, "ko\n");
        }
    }
    else
    {
        log_net_send(fd, json);
        conn_send(fd, json, strlen(json));
    }

    m_server_notify_observers(fd, response);

    cJSON_Delete(response);
    free(json);
    return SUCCESS;
}

static int m_create_json_response(int fd, char *type, char *msg, char *args)
{
    cJSON *response;
    char  *json;

    response = cJSON_CreateObject();
    if (!response) return ERROR;

    cJSON_AddStringToObject(response, "type", type);
    cJSON_AddStringToObject(response, "msg",  msg);
    if (args) cJSON_AddStringToObject(response, "args", args);

    json = cJSON_PrintUnformatted(response);
    if (!json) { cJSON_Delete(response); return ERROR; }

    log_net_send(fd, json);
    conn_send(fd, json, strlen(json));

    m_server_notify_observers(fd, response);

    cJSON_Delete(response);
    free(json);
    return SUCCESS;
}

/* ------------------------------------------------------------------ */
/*  Accept                                                             */
/* ------------------------------------------------------------------ */

int cb_on_accept_success(int fd)
{
    int ret;

    log_msg(LOG_LEVEL_INFO,
        "[SERVER][ACCEPT] New connection accepted: fd=%d\n", fd);

#ifdef USE_SSL
    conn_register(fd, CONN_KIND_WSS);
#else
    conn_register(fd, CONN_KIND_PLAIN);
#endif

    FD_SET(fd, &m_read_fds);
    if (fd > m_max_fd)
        m_max_fd = fd;

    ret = m_create_json_response(fd, "bienvenue", "Knock knock, who's there?", NULL);
    if (ret == ERROR)
    {
        log_msg(LOG_LEVEL_WARN,
            "[SERVER][ACCEPT] fd=%d — failed to send bienvenue\n", fd);
        return ERROR;
    }
    return SUCCESS;
}

static int m_handle_new_client(int fd)
{
    int new_client;

#ifdef USE_SSL
    (void)fd; /* with USE_SSL the SSL layer accepts on its own listening socket */
    new_client = ssl_al_accept_client();
#else
    new_client = accept(fd, NULL, NULL);
#endif
    if (new_client == ERROR)
    {
        log_msg(LOG_LEVEL_ERROR,
            "[SERVER] accept() failed: %s\n", strerror(errno));
        return ERROR;
    }

#ifndef USE_SSL
    cb_on_accept_success(new_client);
#endif

    return SUCCESS;
}

static int m_handle_obs_event(int fd, cJSON *root)
{
    cJSON*  key_value;
    cJSON*  arg;
    int     ret;

    key_value = cJSON_GetObjectItem(root, "action");
    if (!key_value || !cJSON_IsString(key_value))
        return ERROR;

    arg = cJSON_GetObjectItem(root, "arg");

    if (arg && cJSON_IsString(arg))
        ret = game_execute_obs_action(fd, key_value->valuestring, arg->valuestring);
    else
        ret = game_execute_obs_action(fd, key_value->valuestring, NULL);

    return ret;
}

static int m_handle_cmd(int fd, cJSON *root)
{
    cJSON *key_value;
    cJSON *arg;
    int    ret;

    key_value = cJSON_GetObjectItem(root, "cmd");
    if (!key_value || !cJSON_IsString(key_value))
    {
        log_cmd_rejected(fd, "?", "missing 'cmd' field");
        return ERROR;
    }

    arg = cJSON_GetObjectItem(root, "arg");

    log_cmd_received(fd, key_value->valuestring,
        (arg && cJSON_IsString(arg)) ? arg->valuestring : NULL);

    if (arg && cJSON_IsString(arg))
        ret = game_execute_command(fd, key_value->valuestring, arg->valuestring);
    else
        ret = game_execute_command(fd, key_value->valuestring, NULL);

    return ret;
}

static int m_handle_login_admin(int fd, cJSON *root)
{
    (void)root;
    log_auth_fail(fd, "admin login not implemented");
    m_create_json_response(fd, "ko", "Not handled yet", NULL);
    return ERROR;
}

static int m_handle_login_observer(int fd, cJSON *root)
{
    int ret;

    (void)root;
    log_auth_attempt(fd, "observer", NULL);

    ret = game_register_observer(fd);
    if (ret == ERROR)
    {
        log_auth_fail(fd, "game_register_observer failed");
        m_create_json_response(fd, "error", "Failed to register observer", NULL);
        return ERROR;
    }

    log_auth_ok(fd, "observer", NULL);
    log_observer_connect(fd);
    m_create_json_response(fd, "ok", "Observer registered", NULL);
    return ret;
}

static int m_handle_login_client(int fd, cJSON *root)
{
    cJSON  *response;
    cJSON  *key_value;
    cJSON  *map_size;
    int     map_x;
    int     map_y;
    int     ret;
    char   *json;

    key_value = cJSON_GetObjectItem(root, "team-name");
    if (!key_value || !cJSON_IsString(key_value))
    {
        log_auth_fail(fd, "missing 'team-name' in login payload");
        m_create_json_response(fd, "error", "Invalid team name", NULL);
        return ERROR;
    }

    log_auth_attempt(fd, "player", key_value->valuestring);

    ret = game_register_player(fd, key_value->valuestring);
    if (ret == ERROR)
    {
        log_auth_fail(fd, "game_register_player failed (team full or unknown?)");
        m_create_json_response(fd, "error", "Failed to register player", NULL);
        return ERROR;
    }

    log_auth_ok(fd, "player", key_value->valuestring);

    response = cJSON_CreateObject();
    if (!response) return ERROR;

    cJSON_AddStringToObject(response, "type", "welcome");
    cJSON_AddNumberToObject(response, "remaining_clients",
        game_get_team_remaining_clients(fd));

    map_size = cJSON_CreateObject();
    if (!map_size) { cJSON_Delete(response); return ERROR; }

    game_get_map_size(&map_x, &map_y);
    cJSON_AddNumberToObject(map_size, "x", map_x);
    cJSON_AddNumberToObject(map_size, "y", map_y);
    cJSON_AddItemToObject(response, "map_size", map_size);

    int player_x, player_y, player_orientation;
    game_get_player_spawn(fd, &player_x, &player_y, &player_orientation);

    cJSON_AddNumberToObject(response, "x", player_x);
    cJSON_AddNumberToObject(response, "y", player_y);
    cJSON_AddNumberToObject(response, "orientation", player_orientation);

    json = cJSON_PrintUnformatted(response);
    if (!json) { cJSON_Delete(response); return ERROR; }

    log_net_send(fd, json);
    conn_send(fd, json, strlen(json));

    free(json);
    cJSON_Delete(response);
    return ret;
}

static int m_handle_login(int fd, cJSON *root)
{
    cJSON *key_value;
    int    i;
    int    ret;

    /* Validate server key */
    key_value = cJSON_GetObjectItem(root, "key");
    if (!key_value || !cJSON_IsString(key_value))
    {
        log_auth_fail(fd, "missing 'key' field");
        return ERROR;
    }
    if (strcmp(key_value->valuestring, m_server_auth_key) != 0)
    {
        log_auth_fail(fd, "wrong server key");
        m_create_json_response(fd, "error", "Invalid key", NULL);
        return ERROR;
    }

    /* Validate role */
    key_value = cJSON_GetObjectItem(root, "role");
    if (!key_value || !cJSON_IsString(key_value))
    {
        log_auth_fail(fd, "missing 'role' field");
        m_create_json_response(fd, "error", "Invalid team name", NULL);
        return ERROR;
    }

    for (i = 0; i < MAX_LOGIN_ROLES; ++i)
    {
        if (strcmp(key_value->valuestring, login_roles[i]) == 0)
            break;
    }
    if (i == MAX_LOGIN_ROLES)
    {
        log_auth_fail(fd, "unknown role");
        m_create_json_response(fd, "error", "Invalid role", NULL);
        return ERROR;
    }

    ret = m_login_handlers[i](fd, root);
    return ret;
}

/* ------------------------------------------------------------------ */
/*  Per-client event                                                   */
/* ------------------------------------------------------------------ */

static int m_handle_client_message(int fd, char *buffer, int bytes)
{
    client_message_type type;
    cJSON              *key_value;
    cJSON              *root;
    int                 ret;

    buffer[bytes] = '\0';

    log_net_recv(fd, buffer);

    root = cJSON_Parse(buffer);
    if (!root)
    {
        log_msg(LOG_LEVEL_ERROR,
            "[SERVER] fd=%d — JSON parse error near '%s'\n",
            fd, cJSON_GetErrorPtr() ? cJSON_GetErrorPtr() : "?");
        log_msg(LOG_LEVEL_DEBUG,
            "[SERVER] fd=%d — raw buffer: %s\n", fd, buffer);
        return ERROR;
    }

    key_value = cJSON_GetObjectItem(root, "type");
    if (!key_value || !cJSON_IsString(key_value))
    {
        cJSON_Delete(root);
        m_create_json_response(fd, "error", "Invalid JSON format", NULL);
        log_msg(LOG_LEVEL_ERROR,
            "[SERVER] fd=%d — missing 'type' field in: %s\n", fd, buffer);
        return ERROR;
    }

    type = m_get_message_type(key_value->valuestring);
    if (type == type_unknown)
    {
        m_create_json_response(fd, "error", "Unknown message type", NULL);
        log_msg(LOG_LEVEL_WARN,
            "[SERVER] fd=%d — unknown message type='%s'\n",
            fd, key_value->valuestring);
        cJSON_Delete(root);
        return ERROR;
    }

    ret = m_handlers[type](fd, root);
    if (ret == ERROR)
    {
        /* The specific handler already sent an error response */
        log_msg(LOG_LEVEL_DEBUG,
            "[SERVER] fd=%d — handler for type='%s' returned ERROR\n",
            fd, key_value->valuestring);
        cJSON_Delete(root);
        return ERROR;
    }

    cJSON_Delete(root);
    return SUCCESS;
}

static int m_handle_client_event(int fd)
{
    char buffer[4096];
    int  bytes;
    int  ret;

    bytes = conn_recv(fd, buffer, sizeof(buffer) - 1);
    if (bytes <= 0)
    {
        if (bytes == -2)
            return SUCCESS; /* would-block from WS layer */

        if (bytes == -69)
        {
            log_msg(LOG_LEVEL_TRACE,
                "[SERVER] fd=%d — ping handled by WS layer\n", fd);
            return SUCCESS;
        }

        if (bytes == 0)
            log_net_disconnect(fd, "clean close by peer");
        else
            log_net_disconnect(fd, "recv error");


        REMOVE_CLIENT(fd);
        return SUCCESS;
    }

    ret = m_handle_client_message(fd, buffer, bytes);
    if (ret == ERROR)
    {
        /*
         * A bad message does NOT disconnect the client automatically —
         * the handler already sent an error JSON.  Return SUCCESS so
         * server_select keeps running.
         */
        log_msg(LOG_LEVEL_DEBUG,
            "[SERVER] fd=%d — bad message, client kept connected\n", fd);
    }
    return SUCCESS;
}

/* ------------------------------------------------------------------ */
/*  Plain-text listener and handshake (S5e)                            */
/* ------------------------------------------------------------------ */

static int m_init_plain_listener(int port)
{
    struct sockaddr_in addr;
    int                sockfd;
    int                opt = 1;

    sockfd = socket(AF_INET, SOCK_STREAM, 0);
    if (sockfd == -1)
    {
        log_msg(LOG_LEVEL_ERROR, "[SERVER][PLAIN] socket() failed: %s\n", strerror(errno));
        return ERROR;
    }

    if (setsockopt(sockfd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt)) == -1)
    {
        log_msg(LOG_LEVEL_ERROR, "[SERVER][PLAIN] setsockopt(SO_REUSEADDR) failed: %s\n", strerror(errno));
        close(sockfd);
        return ERROR;
    }

    memset(&addr, 0, sizeof(addr));
    addr.sin_family      = AF_INET;
    addr.sin_port        = htons((uint16_t)port);
    addr.sin_addr.s_addr = INADDR_ANY;

    if (bind(sockfd, (struct sockaddr *)&addr, sizeof(addr)) == -1)
    {
        log_msg(LOG_LEVEL_ERROR, "[SERVER][PLAIN] bind() failed on port %d: %s\n", port, strerror(errno));
        close(sockfd);
        return ERROR;
    }

    if (listen(sockfd, 128) == -1)
    {
        log_msg(LOG_LEVEL_ERROR, "[SERVER][PLAIN] listen() failed: %s\n", strerror(errno));
        close(sockfd);
        return ERROR;
    }

    return sockfd;
}

static int m_handle_new_plain_client(int listen_fd)
{
    int         new_client;
    const char *welcome = "BIENVENUE\n";

    new_client = accept(listen_fd, NULL, NULL);
    if (new_client == -1)
    {
        log_msg(LOG_LEVEL_ERROR, "[SERVER][PLAIN] accept() failed: %s\n", strerror(errno));
        return ERROR;
    }
    if (new_client >= FD_SETSIZE)
    {
        log_msg(LOG_LEVEL_WARN, "[SERVER][PLAIN] fd=%d >= FD_SETSIZE, closing\n", new_client);
        close(new_client);
        return ERROR;
    }

    conn_register(new_client, CONN_KIND_PLAIN);
    line_buf_init(&m_plain_bufs[new_client]);
    m_plain_states[new_client] = PLAIN_STATE_AWAIT_TEAM;

    FD_SET(new_client, &m_read_fds);
    if (new_client > m_max_fd)
        m_max_fd = new_client;

    log_msg(LOG_LEVEL_INFO, "[SERVER][PLAIN] New connection accepted: fd=%d\n", new_client);
    if (conn_send(new_client, welcome, strlen(welcome)) == -1)
    {
        REMOVE_CLIENT(new_client);
        return ERROR;
    }
    return SUCCESS;
}

static int m_handle_plain_line(int fd, char *line)
{
    char reply[64];
    int  remaining;
    int  map_x = 0;
    int  map_y = 0;
    int  n;

    if (m_plain_states[fd] == PLAIN_STATE_AWAIT_TEAM)
    {
        if (strcmp(line, "GRAPHIC") == 0)
        {
            log_auth_attempt(fd, "plain-graphic", NULL);
            if (game_register_graphic(fd) == ERROR)
            {
                log_auth_fail(fd, "game_register_graphic failed");
                conn_send(fd, "ko\n", 3);
                return ERROR;
            }
            m_plain_states[fd] = PLAIN_STATE_GRAPHIC;
            log_auth_ok(fd, "plain-graphic", NULL);
            log_observer_connect(fd);
            return SUCCESS;
        }
        log_auth_attempt(fd, "plain-player", line);
        if (game_register_player(fd, line) == ERROR)
        {
            log_auth_fail(fd, "plain-text registration failed");
            conn_send(fd, "ko\n", 3);
            return ERROR;
        }
        remaining = game_get_team_remaining_clients(fd);
        game_get_map_size(&map_x, &map_y);
        n = snprintf(reply, sizeof(reply), "%d\n%d %d\n", remaining, map_x, map_y);
        if (n < 0 || (size_t)n >= sizeof(reply))
            return ERROR;
        if (conn_send(fd, reply, (size_t)n) == -1)
            return ERROR;
        m_plain_states[fd] = PLAIN_STATE_PLAYER;
        log_auth_ok(fd, "plain-player", line);
        return SUCCESS;
    }

    if (m_plain_states[fd] == PLAIN_STATE_GRAPHIC)
    {
        log_net_recv(fd, line);
        return game_execute_gfx_command(fd, line);
    }

    char *space = strchr(line, ' ');
    char *cmd = line;
    char *arg = NULL;

    if (space)
    {
        *space = '\0';
        arg = space + 1;
    }
    if (!cmd || *cmd == '\0')
    {
        m_send_plain_line(fd, "ko\n");
        return SUCCESS;
    }
    log_cmd_received(fd, cmd, arg);
    game_execute_command(fd, cmd, arg);
    return SUCCESS;
}

static int m_handle_plain_event(int fd)
{
    char buffer[4096];
    char line[LINE_BUF_CAP];
    int  bytes;
    int  st;

    bytes = conn_recv(fd, buffer, sizeof(buffer));
    if (bytes <= 0)
    {
        if (bytes == 0)
            log_net_disconnect(fd, "clean close by peer (plain)");
        else
            log_net_disconnect(fd, "recv error (plain)");

        REMOVE_CLIENT(fd);
        return SUCCESS;
    }

    if (line_buf_feed(&m_plain_bufs[fd], buffer, (size_t)bytes) == LINE_TOO_LONG)
    {
        log_msg(LOG_LEVEL_WARN, "[SERVER][PLAIN] fd=%d line buffer overflow, closing\n", fd);
        REMOVE_CLIENT(fd);
        return SUCCESS;
    }

    while ((st = line_buf_next(&m_plain_bufs[fd], line, sizeof(line))) == LINE_OK)
    {
        if (m_handle_plain_line(fd, line) == ERROR)
        {
            REMOVE_CLIENT(fd);
            return SUCCESS;
        }
    }
    if (st == LINE_TOO_LONG)
    {
        log_msg(LOG_LEVEL_WARN, "[SERVER][PLAIN] fd=%d extracted line too long, closing\n", fd);
        REMOVE_CLIENT(fd);
        return SUCCESS;
    }
    return SUCCESS;
}

/* ------------------------------------------------------------------ */
/*  Deferred client removal                                            */
/* ------------------------------------------------------------------ */

static void m_remove_clients(void)
{
    client_list_t *client;
    client_list_t *next_client;

    client = FT_LIST_GET_FIRST(&m_clients);
    while (client)
    {
        next_client = FT_LIST_GET_NEXT(&m_clients, client);
        REMOVE_CLIENT(client->fd);
        free(client);
        client = next_client;
    }
    m_clients = NULL;
}

int server_remove_client(int fd)
{
    client_list_t *client;

    if (fd < 0 || fd > m_max_fd)
        return ERROR;

    client = malloc(sizeof(client_list_t));
    if (!client) return ERROR;

    client->fd = fd;
    FT_LIST_ADD_LAST(&m_clients, client);
    return SUCCESS;
}

/* ------------------------------------------------------------------ */
/*  server_select                                                      */
/* ------------------------------------------------------------------ */

int server_select(void)
{
    fd_set         read_fds;
    int            ret;
    int            fd;
    struct timeval  timeout_buf;
    struct timeval *timeout;
    struct timespec ts;
    sigset_t        blocked;
    sigset_t        previous;

    memcpy(&read_fds, &m_read_fds, sizeof(m_read_fds));

    /* The wait can now be unbounded (paused, or nothing due), so a signal that arrives between
     * "work out how long to sleep" and "sleep" must not be lost: SIGUSR1 (start/pause) or SIGINT
     * would then be ignored until some socket activity. Keep them blocked while the timeout is
     * computed; pselect() unblocks them atomically only once it is inside the wait. */
    sigemptyset(&blocked);
    sigaddset(&blocked, SIGUSR1);
    sigaddset(&blocked, SIGINT);
    sigaddset(&blocked, SIGTERM);
    sigprocmask(SIG_BLOCK, &blocked, &previous);

    timeout = time_api_next_timeout(NULL, game_next_deadline(), &timeout_buf);
    if (timeout)
    {
        ts.tv_sec  = timeout->tv_sec;
        ts.tv_nsec = timeout->tv_usec * 1000L;
    }

    ret = pselect(m_max_fd + 1, &read_fds, NULL, NULL, timeout ? &ts : NULL, &previous);
    sigprocmask(SIG_SETMASK, &previous, NULL);

    /* select() may have slept for a long time. Bring the game clock up to date NOW, before any
     * message is handled: commands are scheduled as "current time units + delay", and with a stale
     * clock they would be due too early (a command sent after an idle spell ran immediately). */
    time_api_update(NULL);

    if (ret < 0)
    {
        if (errno == EINTR) return 0;
        log_msg(LOG_LEVEL_ERROR,
            "[SERVER] select() error: ret=%d max_fd=%d errno=%d\n",
            ret, m_max_fd, errno);
        return ERROR;
    }
    if (ret == 0)
        return 0; /* timeout — nothing to do */

    for (fd = 0; fd <= m_max_fd; ++fd)
    {
        if (!FD_ISSET(fd, &read_fds))
            continue;

        if (fd == m_sock_plain)
        {
            if (m_handle_new_plain_client(fd) == ERROR)
            {
                log_msg(LOG_LEVEL_ERROR,
                    "[SERVER][PLAIN] Failed to accept new plain connection\n");
            }
        }
        else if (fd == m_sock_server)
        {
            if (m_handle_new_client(fd) == ERROR)
            {
                log_msg(LOG_LEVEL_ERROR,
                    "[SERVER] Failed to accept new connection\n");
            }
        }
        else if (conn_get_kind(fd) == CONN_KIND_PLAIN)
        {
            if (m_handle_plain_event(fd) == ERROR)
            {
                log_msg(LOG_LEVEL_ERROR,
                    "[SERVER][PLAIN] Unrecoverable error for fd=%d - removing\n", fd);
                REMOVE_CLIENT(fd);
            }
        }
        else
        {
            if (m_handle_client_event(fd) == ERROR)
            {
                log_msg(LOG_LEVEL_ERROR,
                    "[SERVER] Unrecoverable error for fd=%d - removing\n", fd);
                REMOVE_CLIENT(fd);
            }
        }
    }

    m_remove_clients();
    return ret;
}

/* ------------------------------------------------------------------ */
/*  Init / cleanup                                                     */
/* ------------------------------------------------------------------ */

void server_set_auth_key(const char *key)
{
    if (!key || !*key)
        key = DEFAULT_SERVER_KEY;
    snprintf(m_server_auth_key, sizeof(m_server_auth_key), "%s", key);
}

int init_server(int plain_port, int wss_port, char *cert, char *key)
{
    conn_reset();
    memset(m_plain_states, 0, sizeof(m_plain_states));
    FD_ZERO(&m_read_fds);
    m_max_fd = -1;
    m_sock_plain = -1;
    m_sock_server = -1;

    m_sock_plain = m_init_plain_listener(plain_port);
    if (m_sock_plain == ERROR)
    {
        log_msg(LOG_LEVEL_ERROR,
            "[SERVER][PLAIN] Failed to bind plain-text port %d\n", plain_port);
        return ERROR;
    }
    FD_SET(m_sock_plain, &m_read_fds);
    if (m_sock_plain > m_max_fd)
        m_max_fd = m_sock_plain;

    log_msg(LOG_LEVEL_BOOT,
        "[SERVER][PLAIN] Listening socket ready: fd=%d port=%d\n",
        m_sock_plain, plain_port);

    if (wss_port > 0)
    {
        m_sock_server = init_ssl_al(cert, key, wss_port, cb_on_accept_success);
        if (m_sock_server == ERROR)
        {
            log_msg(LOG_LEVEL_ERROR,
                "[SERVER] init_ssl_al() failed on wss_port=%d\n", wss_port);
            close(m_sock_plain);
            m_sock_plain = -1;
            return ERROR;
        }
        set_server_socket(m_sock_server);
        FD_SET(m_sock_server, &m_read_fds);
        if (m_sock_server > m_max_fd)
            m_max_fd = m_sock_server;

        log_msg(LOG_LEVEL_BOOT,
            "[SERVER][WSS] Listening socket ready: fd=%d port=%d\n",
            m_sock_server, wss_port);
    }
    return SUCCESS;
}

void cleanup_server(void)
{
    int fd;

    for (fd = 0; fd <= m_max_fd; ++fd)
    {
        if (fd != m_sock_server && fd != m_sock_plain && FD_ISSET(fd, &m_read_fds))
            REMOVE_CLIENT(fd);
    }
    if (m_sock_plain >= 0)
    {
        FD_CLR(m_sock_plain, &m_read_fds);
        close(m_sock_plain);
        m_sock_plain = -1;
    }
    if (m_sock_server >= 0)
    {
        FD_CLR(m_sock_server, &m_read_fds);
        cleanup_ssl_al();
        m_sock_server = -1;
        ssl_table_free();
    }
    memset(m_plain_states, 0, sizeof(m_plain_states));
    conn_reset();
    log_msg(LOG_LEVEL_INFO, "[SERVER] Cleaned up\n");
}
