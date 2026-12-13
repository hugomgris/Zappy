#ifndef GAME_H
#define GAME_H

#include "game_structs.h"
#include <stdint.h>

int game_play();
int game_has_winner(void);
uint64_t game_next_deadline(void);
int game_init(int width, int height, char **teams, int nb_teams);
void game_clean();
int game_register_player(int fd, char *team_name);
int game_register_observer(int fd);
int game_register_graphic(int fd);
int game_execute_gfx_command(int fd, char *line);
void game_remove_observer(int fd);
int game_execute_command(int fd, char *cmd, char *arg);
int game_execute_obs_action(int fd, char *cmd, char *arg);

int game_get_client_count();
int m_game_get_client_from_fd(int fd, client **c);
int game_get_player_id_from_fd(int fd);
int game_get_team_count();
int game_get_team_remaining_clients(int fd);
void game_get_map_size(int *width, int *height);
void game_get_player_spawn(int fd, int *x, int *y, int *orientation);


int game_kill_player(int fd);

observer** game_get_observers();

#endif /* GAME_H */
