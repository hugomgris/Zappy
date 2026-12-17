#include "vendor/unity.h"
#include "game.h"
#include "time_api.h"
#include "log.h"
#include "config_file.h"
#include <cJSON.h>
#include <stdarg.h>
#include <string.h>

/* ---- Link-seam stubs for log.c, time_api.c, config_file.c, server.c ---- */
void log_msg(log_level level, const char *fmt, ...) { (void)level; (void)fmt; }

static time_api g_fake_time = { .t = 100, .current_time_units = 0 };
time_api *time_api_get_local(void) { return &g_fake_time; }
void time_api_pause(time_api *api) { (void)api; }
int time_api_update_t(time_api *api, int t) { (void)api; (void)t; return 0; }
int time_api_schedule_client_event(time_api *api, event_buffer *b, int d,
    int (*cb)(void *, void *), void *data, void *arg)
{
    (void)api; (void)b; (void)d; (void)cb; (void)data; (void)arg;
    return 0;
}
int time_api_schedule_client_event_front(time_api *api, event_buffer *b, int d,
    int (*cb)(void *, void *), void *data, void *arg)
{
    (void)api; (void)b; (void)d; (void)cb; (void)data; (void)arg;
    return 0;
}
int time_api_process_client_events(time_api *api, event_buffer *b) { (void)api; (void)b; return 0; }
int time_api_schedule_single_event(time_api *api, event *e, int d,
    int (*cb)(void *, void *), void *data, void *arg)
{
    (void)api; (void)e; (void)d; (void)cb; (void)data; (void)arg;
    return 0;
}
int time_api_process_single_event(time_api *api, event *e) { (void)api; (void)e; return 0; }

void parse_set_life_unit(int *dst) { *dst = 126; }
void parse_set_start_life_units(int *dst) { *dst = 10; }
void parse_set_initial_density(spawn_ctx *dst) { memset(dst, 0, sizeof(*dst)); }
void parse_set_commands_delay(command cmds[MAX_COMMANDS]) { (void)cmds; }
void parse_set_nb_clients(int *dst) { *dst = 6; }
void parse_set_respawn_context(spawn_ctx *dst) { memset(dst, 0, sizeof(*dst)); }
bool parse_respawn_resources(void) { return false; }

/* Recording seam for outgoing responses */
#define MAX_RECORDED 16
static struct {
    int  fd;
    int  pid;      /* the player_id the observer layer would attach (-1 = no player found) */
    char cmd[32];
    char status[32];
} g_sent[MAX_RECORDED];
static int g_sent_count;

static void record_send(int fd, const char *cmd, const char *status)
{
    if (g_sent_count < MAX_RECORDED)
    {
        g_sent[g_sent_count].fd = fd;
        g_sent[g_sent_count].pid = game_get_player_id_from_fd(fd);
        snprintf(g_sent[g_sent_count].cmd, sizeof(g_sent[g_sent_count].cmd), "%s", cmd ? cmd : "");
        snprintf(g_sent[g_sent_count].status, sizeof(g_sent[g_sent_count].status), "%s", status ? status : "");
    }
    g_sent_count++;
}

int server_create_response_msg(int fd, char *cmd, char *arg, char *status)
{
    (void)arg;
    record_send(fd, cmd, status);
    return 0;
}

int server_create_response_to_command(int fd, char *cmd, char *arg, char *status)
{
    (void)arg;
    record_send(fd, cmd, status);
    return 0;
}

int server_send(int fd, char *msg) { (void)fd; (void)msg; return 0; }
int server_send_json(int fd, void *json) { (void)fd; (void)json; return 0; }
int server_remove_client(int fd) { (void)fd; return 0; }
void server_notify_observers_broadcast(cJSON *notification) { (void)notification; }

#include "../../server/srcs/game/game.c"

void setUp(void)
{
    char *teams[] = { "team1", NULL };
    g_sent_count = 0;
    memset(g_sent, 0, sizeof(g_sent));
    memset(&m_server, 0, sizeof(m_server));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_init(10, 10, teams, 1));
}

void tearDown(void)
{
    game_clean();
}

void test_player_ids_are_monotonic_and_decoupled_from_fd(void)
{
    client *c1 = NULL;
    client *c2 = NULL;

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(20, "team1"));

    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c1));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(20, &c2));

    TEST_ASSERT_EQUAL_INT(10, c1->socket_fd);
    TEST_ASSERT_EQUAL_INT(20, c2->socket_fd);
    TEST_ASSERT_EQUAL_INT(1, c1->player->id);
    TEST_ASSERT_EQUAL_INT(2, c2->player->id);
}

void test_egg_hatch_and_claim_preserves_stable_player_id(void)
{
    client *c1 = NULL;
    client *c_claimed = NULL;

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c1));
    TEST_ASSERT_EQUAL_INT(1, c1->player->id);

    t_egg egg = { .id = 0, .team_id = 0, .pos = {2, 3}, .dir = EAST };
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_egg_create_player(&egg, NULL));

    /* Find the hatched unclaimed player */
    player *hatched = MAP(2, 3)->players;
    TEST_ASSERT_NOT_NULL(hatched);
    int egg_player_id = hatched->id;
    TEST_ASSERT_EQUAL_INT(2, egg_player_id);
    TEST_ASSERT_TRUE(hatched->to_be_claimed);

    /* Claim the egg on fd=42: socket_fd updates to 42, player.id stays 2 */
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(42, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(42, &c_claimed));
    TEST_ASSERT_EQUAL_PTR(hatched, c_claimed->player);
    TEST_ASSERT_EQUAL_INT(42, c_claimed->socket_fd);
    TEST_ASSERT_FALSE(c_claimed->player->to_be_claimed);
    TEST_ASSERT_EQUAL_INT(egg_player_id, c_claimed->player->id);
}

void test_expulse_does_not_write_to_stale_fd_of_disconnected_player(void)
{
    client *c1 = NULL;
    client *c2 = NULL;

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(11, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c1));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(11, &c2));

    /* Put both players on (4, 4), c2 facing EAST */
    m_game_move_player(c1->player, 4, 4);
    m_game_move_player(c2->player, 4, 4);
    c2->player->dir = EAST;

    /* c1 disconnects (socket_fd becomes -1), before game_play() reaps c1 */
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_kill_player(10));
    TEST_ASSERT_EQUAL_INT(-1, c1->socket_fd);

    /* OS recycles fd=10 for a brand new player on another tile (8, 8) */
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    client *c_new = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c_new));
    m_game_move_player(c_new->player, 8, 8);

    /* The recycled fd gets a NEW player id: ids never repeat, even when fds do. */
    TEST_ASSERT_EQUAL_INT(3, c_new->player->id);

    g_sent_count = 0;
    m_command_expulse(c2->player, NULL);

    /* Only c2 (fd=11) should receive "expulse ok"; fd=10 must NEVER receive "deplacement" */
    for (int i = 0; i < g_sent_count; i++)
    {
        TEST_ASSERT_NOT_EQUAL_INT_MESSAGE(10, g_sent[i].fd,
            "Disconnected player's stale fd=10 received a message!");
    }
    TEST_ASSERT_EQUAL_INT(1, g_sent_count);
    TEST_ASSERT_EQUAL_INT(11, g_sent[0].fd);
    TEST_ASSERT_EQUAL_STRING("expulse", g_sent[0].cmd);
}

/* The observer layer turns a socket fd into the player id the GUI keys everything on. */
void test_player_id_lookup_by_fd(void)
{
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(20, "team1"));

    TEST_ASSERT_EQUAL_INT(1, game_get_player_id_from_fd(10));
    TEST_ASSERT_EQUAL_INT(2, game_get_player_id_from_fd(20));
    TEST_ASSERT_EQUAL_INT(-1, game_get_player_id_from_fd(99));  /* not a player fd */
    TEST_ASSERT_EQUAL_INT(-1, game_get_player_id_from_fd(-1));

    /* once disconnected, the fd no longer maps to anybody (it may be recycled) */
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_kill_player(10));
    TEST_ASSERT_EQUAL_INT(-1, game_get_player_id_from_fd(10));
}

/* Regression for the GUI: the death notice must carry the dying player's id. */
void test_death_notification_carries_the_player_id(void)
{
    client *c2 = NULL;

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(11, "team1"));   /* fd 11, player id 2 */
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(11, &c2));
    TEST_ASSERT_EQUAL_INT(2, c2->player->id);

    c2->player->inv.nourriture = 0;      /* nothing left to eat ... */
    c2->player->die_time = 0;            /* ... and its life is over */
    g_sent_count = 0;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_player_die(c2));   /* frees c2 and its player */

    int found = 0;
    for (int i = 0; i < g_sent_count; i++)
    {
        if (strcmp(g_sent[i].status, "died") == 0)
        {
            found = 1;
            TEST_ASSERT_EQUAL_INT(11, g_sent[i].fd);
            TEST_ASSERT_EQUAL_INT_MESSAGE(2, g_sent[i].pid,
                "the observer would be told the wrong player_id for the death");
        }
    }
    TEST_ASSERT_EQUAL_INT_MESSAGE(1, found, "no death notification was sent");
}

/* team->players[] and p2c[] hold PLAYER IDS now; removal must find the right entry,
 * including for a player that was an egg and got claimed. */
void test_team_bookkeeping_follows_player_ids_through_an_egg_claim(void)
{
    client *c_claimed = NULL;
    team *t = &m_server.teams[0];

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));      /* id 1 */
    t_egg egg = { .id = 0, .team_id = 0, .pos = {2, 3}, .dir = EAST };
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_egg_create_player(&egg, NULL));        /* id 2, waiting */
    TEST_ASSERT_EQUAL_INT(1, t->current_players);
    TEST_ASSERT_EQUAL_INT(1, t->p2c_pending);
    TEST_ASSERT_EQUAL_INT(2, t->p2c[0]);

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(42, "team1"));      /* claims id 2 */
    TEST_ASSERT_EQUAL_INT(2, t->current_players);
    TEST_ASSERT_EQUAL_INT(0, t->p2c_pending);
    TEST_ASSERT_EQUAL_INT(2, t->players[1]);

    /* the claimed player leaves: exactly its own entry disappears, player 1 stays */
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(42, &c_claimed));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_team_remove_player_from_team(c_claimed->player));
    TEST_ASSERT_EQUAL_INT(1, t->current_players);
    TEST_ASSERT_EQUAL_INT(1, t->players[0]);
}

void test_full_team_hatched_egg_advertises_one_slot(void)
{
    for (int fd = 10; fd < 16; ++fd)
        TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(fd, "team1"));
    TEST_ASSERT_EQUAL_INT(0, game_get_team_remaining_clients(10));
    t_egg egg = { .id = 20, .team_id = 0, .pos = {2, 3}, .dir = EAST };
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_egg_create_player(&egg, NULL));
    TEST_ASSERT_EQUAL_INT(1, game_get_team_remaining_clients(10));
}

void test_full_team_can_claim_hatched_egg(void)
{
    client *claimed = NULL;
    for (int fd = 10; fd < 16; ++fd)
        TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(fd, "team1"));
    t_egg egg = { .id = 21, .team_id = 0, .pos = {2, 3}, .dir = EAST };
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_egg_create_player(&egg, NULL));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(42, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(42, &claimed));
    TEST_ASSERT_NOT_NULL(claimed);
    TEST_ASSERT_EQUAL_INT(7, m_server.teams[0].current_players);
    TEST_ASSERT_EQUAL_INT(0, m_server.teams[0].p2c_pending);
    TEST_ASSERT_EQUAL_INT(0, game_get_team_remaining_clients(42));
    TEST_ASSERT_EQUAL_INT(21, claimed->player->egg_id);
}

void test_hatched_egg_adds_to_existing_vacancies(void)
{
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(5, game_get_team_remaining_clients(10));
    t_egg egg = { .id = 22, .team_id = 0, .pos = {2, 3}, .dir = EAST };
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_egg_create_player(&egg, NULL));
    TEST_ASSERT_EQUAL_INT(6, game_get_team_remaining_clients(10));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(42, "team1"));
    TEST_ASSERT_EQUAL_INT(5, game_get_team_remaining_clients(42));
}

void test_unclaimed_egg_removal_removes_only_its_slot(void)
{
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    t_egg egg = { .id = 23, .team_id = 0, .pos = {2, 3}, .dir = EAST };
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_egg_create_player(&egg, NULL));
    int pid = m_server.teams[0].p2c[0];
    client *unclaimed = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_player_id(pid, &unclaimed));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_team_remove_player_from_team(unclaimed->player));
    TEST_ASSERT_EQUAL_INT(5, game_get_team_remaining_clients(10));
}

void test_multiple_egg_claims_grow_connected_storage(void)
{
    for (int fd = 10; fd < 16; ++fd)
        TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(fd, "team1"));
    for (int i = 0; i < 12; ++i) {
        t_egg egg = { .id = 30+i, .team_id = 0, .pos = {2, 3}, .dir = EAST };
        TEST_ASSERT_EQUAL_INT(SUCCESS, m_egg_create_player(&egg, NULL));
    }
    TEST_ASSERT_EQUAL_INT(12, game_get_team_remaining_clients(10));
    for (int i = 0; i < 12; ++i) {
        TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(100+i, "team1"));
        TEST_ASSERT_EQUAL_INT(11-i, game_get_team_remaining_clients(10));
    }
    TEST_ASSERT_EQUAL_INT(18, m_server.teams[0].current_players);
    TEST_ASSERT_EQUAL_INT(ERROR, game_register_player(200, "team1"));
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_player_ids_are_monotonic_and_decoupled_from_fd);
    RUN_TEST(test_egg_hatch_and_claim_preserves_stable_player_id);
    RUN_TEST(test_expulse_does_not_write_to_stale_fd_of_disconnected_player);
    RUN_TEST(test_player_id_lookup_by_fd);
    RUN_TEST(test_death_notification_carries_the_player_id);
    RUN_TEST(test_team_bookkeeping_follows_player_ids_through_an_egg_claim);
    RUN_TEST(test_full_team_hatched_egg_advertises_one_slot);
    RUN_TEST(test_full_team_can_claim_hatched_egg);
    RUN_TEST(test_hatched_egg_adds_to_existing_vacancies);
    RUN_TEST(test_unclaimed_egg_removal_removes_only_its_slot);
    RUN_TEST(test_multiple_egg_claims_grow_connected_storage);
    return UNITY_END();
}

conn_kind_t conn_get_kind(int fd) { (void)fd; return CONN_KIND_WSS; }
