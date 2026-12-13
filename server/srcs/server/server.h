#include <cJSON.h>

#ifndef SERVER_H
#define SERVER_H

int server_select();
void server_set_auth_key(const char *key);
int init_server(int plain_port, int wss_port, char* cert, char* key);
void cleanup_server();

int server_send(int fd, char *msg);

int server_create_response_to_command(int fd, char *cmd, char *arg, char* status);
int server_send_json(int fd, void* resp);
int server_remove_client(int fd);

// Hugo <3
void server_notify_observers_broadcast(cJSON *notification);

int server_create_response_msg(int fd, char *cmd, char *arg, char *status);

#endif /* SERVER_H */
