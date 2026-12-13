#ifndef CONFIG_FILE_H
#define CONFIG_FILE_H

#include "../game/game_structs.h"
#include "../log/log.h"

void parse_set_initial_density(spawn_ctx* ctx);
void parse_set_commands_delay(command cmd[MAX_COMMANDS]);
void parse_set_nb_clients(int* nb_clients);
void parse_override_nb_clients(int nb_clients);
void parse_override_time_unit(int time_unit);
int parse_config(const char *filename);
int parse_config_defaults(void); /* built-in defaults, used when no config file exists */
int parse_get_time_unit(void); 

bool parse_respawn_resources();
void parse_set_respawn_context(spawn_ctx* ctx);
void parse_set_start_life_units(int* start_life_units);
void parse_set_life_unit(int* life_unit);
void parse_set_log_config(log_config* log);

void parse_get_certificates(char** cert, char** key);
const char* parse_get_server_key(void);
void parse_override_server_key(const char *server_key);

void parse_free_config();

#endif /* CONFIG_FILE_H */
