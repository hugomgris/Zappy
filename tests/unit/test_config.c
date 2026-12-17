#include "vendor/unity.h"
#include <stdbool.h>
#include "game_structs.h"
#include "log.h"
#include "config_file.h"
#include "parse_arg.h"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* Link-seam stub for log.c: the code under test calls log_msg(), we do not want real logging. */
void log_msg(log_level level, const char *fmt, ...) { (void)level; (void)fmt; }

/* Include the files under test: this gives the test access to their static state. */
#include "../../server/srcs/parse_arg/config_file.c"
#include "../../server/srcs/parse_arg/parse_arg.c"

void setUp(void)
{
    parse_free_config();
    optind = 1;
}

void tearDown(void)
{
    parse_free_config();
}

/* Write `content` to a fresh temporary file and parse it as the server config.
 * (mkstemp: unique name, no collision between runs.) Returns parse_config()'s result. */
static int parse_config_from_string(const char *content)
{
    char path[] = "/tmp/zappy_unit_cfg_XXXXXX";
    int fd = mkstemp(path);
    TEST_ASSERT_TRUE(fd >= 0);
    TEST_ASSERT_EQUAL_INT((int)strlen(content), (int)write(fd, content, strlen(content)));
    close(fd);
    int ret = parse_config(path);
    unlink(path);
    return ret;
}

void test_config_defaults_populate_expected_values(void)
{
    int nb_clients = 0;
    int life_unit = 0;
    int start_life = 0;
    command cmds[MAX_COMMANDS];
    memset(cmds, 0, sizeof(cmds));

    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_config_defaults());
    TEST_ASSERT_EQUAL_INT(100, parse_get_time_unit());

    parse_set_nb_clients(&nb_clients);
    parse_set_life_unit(&life_unit);
    parse_set_start_life_units(&start_life);
    parse_set_commands_delay(cmds);

    TEST_ASSERT_EQUAL_INT(100, nb_clients);
    TEST_ASSERT_EQUAL_INT(126, life_unit);
    TEST_ASSERT_EQUAL_INT(10, start_life);
    TEST_ASSERT_EQUAL_INT(7, cmds[AVANCE].delay);
    TEST_ASSERT_EQUAL_INT(300, cmds[INCANTATION].delay);
    TEST_ASSERT_TRUE(parse_respawn_resources());
}

void test_parse_config_reads_custom_file_and_ignores_comments(void)
{
    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_config_from_string(
        "# Sample config\n"
        "TIME_UNIT = 25\n"
        "NUMBER_OF_CLIENTS = 12\n"
        "DELAY_AVANCE = 14\n"
        "SPAWN_MORE_RESOURCES = 0\n"
        "DENSITY_LINEMATE = 0.25\n"
        "CERT_CERT = /tmp/custom_cert.pem\n"
        "CERT_KEY = /tmp/custom_key.pem\n"));

    int nb_clients = 0;
    spawn_ctx density;
    command cmds[MAX_COMMANDS];
    char *cert = "default_cert.pem";
    char *key = "default_key.pem";

    memset(&density, 0, sizeof(density));
    memset(cmds, 0, sizeof(cmds));

    TEST_ASSERT_EQUAL_INT(25, parse_get_time_unit());
    parse_set_nb_clients(&nb_clients);
    parse_set_initial_density(&density);
    parse_set_commands_delay(cmds);
    parse_get_certificates(&cert, &key);

    TEST_ASSERT_EQUAL_INT(12, nb_clients);
    TEST_ASSERT_EQUAL_INT(14, cmds[AVANCE].delay);
    TEST_ASSERT_FALSE(parse_respawn_resources());
    TEST_ASSERT_DOUBLE_WITHIN(1e-6, 0.25, density.d_linemate);
    TEST_ASSERT_EQUAL_STRING("/tmp/custom_cert.pem", cert);
    TEST_ASSERT_EQUAL_STRING("/tmp/custom_key.pem", key);
}

/* Regression (S1b review). A stray free() of LOG_FILE_PATH inside the CERT_KEY branch of
 * parse_config() set the path to NULL whenever a config file had a CERT_KEY line, so log_init()
 * called fopen(NULL): "log_init: fopen: Bad address" and no log file. The shipped `config` has
 * LOG_FILE_PATH before CERT_KEY, exactly the order that triggered it. */
void test_log_file_path_set_in_config_reaches_the_logger(void)
{
    log_config lc;
    memset(&lc, 0, sizeof(lc));

    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_config_from_string(
        "LOG_FILE_PATH = /tmp/zappy_custom.log\n"
        "CERT_CERT = c.pem\n"
        "CERT_KEY = k.pem\n"));
    parse_set_log_config(&lc);

    TEST_ASSERT_NOT_NULL(lc.LOG_FILE_PATH);
    TEST_ASSERT_EQUAL_STRING("/tmp/zappy_custom.log", lc.LOG_FILE_PATH);
}

void test_default_log_file_path_survives_a_cert_key_line(void)
{
    log_config lc;
    memset(&lc, 0, sizeof(lc));

    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_config_from_string("CERT_KEY = k.pem\n"));
    parse_set_log_config(&lc);

    TEST_ASSERT_NOT_NULL(lc.LOG_FILE_PATH);
    TEST_ASSERT_EQUAL_STRING("log.txt", lc.LOG_FILE_PATH);
}

void test_parse_config_missing_file_returns_error(void)
{
    TEST_ASSERT_EQUAL_INT(ERROR, parse_config("/tmp/nonexistent_zappy_cfg_12345.cfg"));
    TEST_ASSERT_EQUAL_INT(100, parse_get_time_unit());
}

void test_parse_args_parses_standard_flags_and_multiple_teams(void)
{
    char *argv[] = {
        "zappy",
        "-p", "4242",
        "-x", "15",
        "-y", "20",
        "-n", "alpha", "beta", "gamma",
        "-c", "6",
        "-t", "50",
        NULL
    };
    int argc = 15;
    t_args args;
    memset(&args, 0, sizeof(args));

    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_args(argc, argv, &args));
    TEST_ASSERT_EQUAL_INT(4242, args.port);
    TEST_ASSERT_EQUAL_UINT32(15, args.width);
    TEST_ASSERT_EQUAL_UINT32(20, args.height);
    TEST_ASSERT_EQUAL_INT(6, args.nb_clients);
    TEST_ASSERT_EQUAL_INT64(50, args.time_unit);
    TEST_ASSERT_EQUAL_UINT16(3, args.nb_teams);
    TEST_ASSERT_EQUAL_STRING("alpha", args.teams[0]);
    TEST_ASSERT_EQUAL_STRING("beta", args.teams[1]);
    TEST_ASSERT_EQUAL_STRING("gamma", args.teams[2]);
    TEST_ASSERT_NULL(args.teams[3]);
}

void test_parse_args_accepts_positional_port_shorthand(void)
{
    char *default_teams[] = { "team1", NULL };
    char *argv[] = { "zappy", "5555", NULL };
    t_args args;
    memset(&args, 0, sizeof(args));
    args.width = 10;
    args.height = 10;
    args.time_unit = 100;
    args.teams = default_teams;
    args.nb_teams = 1;

    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_args(2, argv, &args));
    TEST_ASSERT_EQUAL_INT(5555, args.port);
}

void test_cli_flags_override_config_file_values(void);
void test_config_file_values_apply_when_cli_omits_flags(void);


void test_server_key_defaults_config_and_cli_override(void)
{
    char path[] = "/tmp/zappy_s9_cfg_XXXXXX";
    int fd = mkstemp(path);
    TEST_ASSERT_TRUE(fd >= 0);
    const char *cfg = "SERVER_KEY=CONFIG_SECRET_KEY\n";
    TEST_ASSERT_EQUAL_INT((int)strlen(cfg), (int)write(fd, cfg, strlen(cfg)));
    close(fd);

    /* 1. Built-in default */
    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_config_defaults());
    TEST_ASSERT_EQUAL_STRING("SOME_KEY", parse_get_server_key());
    parse_free_config();

    /* 2. Config file overrides default */
    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_config(path));
    TEST_ASSERT_EQUAL_STRING("CONFIG_SECRET_KEY", parse_get_server_key());
    parse_free_config();

    /* 3. CLI --server-key overrides config file */
    t_args args;
    memset(&args, 0, sizeof(args));
    char *argv[] = {
        "zappy", "-p", "4242", "-x", "10", "-y", "10",
        "-n", "team1", "-c", "6", "-t", "100",
        "-f", path, "--server-key", "CLI_SECRET_KEY", NULL
    };
    optind = 1;
    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_args(17, argv, &args));
    TEST_ASSERT_EQUAL_INT(SUCCESS, apply_runtime_config(&args));
    TEST_ASSERT_EQUAL_STRING("CLI_SECRET_KEY", parse_get_server_key());
    parse_free_config();
    unlink(path);
}


void test_shipped_active_uses_subject_incantation_delay(void)
{
    command cmds[MAX_COMMANDS];
    memset(cmds, 0, sizeof(cmds));
    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_config("config"));
    parse_set_commands_delay(cmds);
    TEST_ASSERT_EQUAL_INT(300, cmds[INCANTATION].delay);
}

void test_shipped_base_uses_subject_incantation_delay(void)
{
    command cmds[MAX_COMMANDS];
    memset(cmds, 0, sizeof(cmds));
    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_config("config_base"));
    parse_set_commands_delay(cmds);
    TEST_ASSERT_EQUAL_INT(300, cmds[INCANTATION].delay);
}

void test_shipped_production_uses_subject_incantation_delay(void)
{
    command cmds[MAX_COMMANDS];
    memset(cmds, 0, sizeof(cmds));
    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_config("config_production"));
    parse_set_commands_delay(cmds);
    TEST_ASSERT_EQUAL_INT(300, cmds[INCANTATION].delay);
}

void test_explicit_custom_incantation_delay_is_still_supported(void)
{
    command cmds[MAX_COMMANDS] = {0};
    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_config_from_string("DELAY_INCANTATION=120\n"));
    parse_set_commands_delay(cmds);
    TEST_ASSERT_EQUAL_INT(120, cmds[INCANTATION].delay);
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_explicit_custom_incantation_delay_is_still_supported);
    RUN_TEST(test_shipped_production_uses_subject_incantation_delay);
    RUN_TEST(test_shipped_base_uses_subject_incantation_delay);
    RUN_TEST(test_shipped_active_uses_subject_incantation_delay);
    RUN_TEST(test_config_defaults_populate_expected_values);
    RUN_TEST(test_parse_config_reads_custom_file_and_ignores_comments);
    RUN_TEST(test_log_file_path_set_in_config_reaches_the_logger);
    RUN_TEST(test_default_log_file_path_survives_a_cert_key_line);
    RUN_TEST(test_parse_config_missing_file_returns_error);
    RUN_TEST(test_parse_args_parses_standard_flags_and_multiple_teams);
    RUN_TEST(test_parse_args_accepts_positional_port_shorthand);
    RUN_TEST(test_cli_flags_override_config_file_values);
    RUN_TEST(test_config_file_values_apply_when_cli_omits_flags);
    RUN_TEST(test_server_key_defaults_config_and_cli_override);
    return UNITY_END();
}

void test_cli_flags_override_config_file_values(void)
{
    char path[] = "/tmp/zappy_unit_cli_XXXXXX";
    int fd = mkstemp(path);
    const char *cfg = "TIME_UNIT = 100\nNUMBER_OF_CLIENTS = 20\n";
    TEST_ASSERT_TRUE(fd >= 0);
    TEST_ASSERT_EQUAL_INT((int)strlen(cfg), (int)write(fd, cfg, strlen(cfg)));
    close(fd);

    unsetenv("ZAPPY_TIME_UNIT");
    char *argv[] = {
        "zappy", "-p", "4242", "-n", "team1", "-t", "13", "-c", "4", "-f", path, NULL
    };
    t_args args;
    memset(&args, 0, sizeof(args));
    args.width = 10;
    args.height = 10;
    args.nb_clients = 20;
    args.time_unit = 100;

    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_args(11, argv, &args));
    TEST_ASSERT_EQUAL_INT(SUCCESS, apply_runtime_config(&args));

    int nb_clients = 0;
    parse_set_nb_clients(&nb_clients);
    unlink(path);

    TEST_ASSERT_EQUAL_INT64(13, args.time_unit);
    TEST_ASSERT_EQUAL_INT(13, parse_get_time_unit());
    TEST_ASSERT_EQUAL_INT(4, args.nb_clients);
    TEST_ASSERT_EQUAL_INT(4, nb_clients);
}

void test_config_file_values_apply_when_cli_omits_flags(void)
{
    char path[] = "/tmp/zappy_unit_cfgonly_XXXXXX";
    int fd = mkstemp(path);
    const char *cfg = "TIME_UNIT = 37\nNUMBER_OF_CLIENTS = 9\n";
    TEST_ASSERT_TRUE(fd >= 0);
    TEST_ASSERT_EQUAL_INT((int)strlen(cfg), (int)write(fd, cfg, strlen(cfg)));
    close(fd);

    unsetenv("ZAPPY_TIME_UNIT");
    char *argv[] = {
        "zappy", "-p", "4242", "-n", "team1", "-f", path, NULL
    };
    t_args args;
    memset(&args, 0, sizeof(args));
    args.width = 10;
    args.height = 10;
    args.nb_clients = 20;
    args.time_unit = 100;

    TEST_ASSERT_EQUAL_INT(SUCCESS, parse_args(7, argv, &args));
    TEST_ASSERT_EQUAL_INT(SUCCESS, apply_runtime_config(&args));

    int nb_clients = 0;
    parse_set_nb_clients(&nb_clients);
    unlink(path);

    TEST_ASSERT_EQUAL_INT64(37, args.time_unit);
    TEST_ASSERT_EQUAL_INT(9, args.nb_clients);
    TEST_ASSERT_EQUAL_INT(9, nb_clients);
}
