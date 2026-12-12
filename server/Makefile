NAME = zappy

#########
RM = rm -rf
CC = cc
# CFLAGS		= -Werror -Wextra -Wall -g -O3 -I$(OPENSSL_BUILD_DIR)/include -I$(THIRD_PARTY_PATH)/cJSON -Iinc  #-DDEBUG
# CFLAGS		= -Werror -Wextra -Wall -g -O3 -I$(OPENSSL_BUILD_DIR)/include -I$(THIRD_PARTY_PATH)/cJSON -Iinc  -DUSE_SSL #-DDEBUG
CFLAGS			= -std=gnu17 $(WARN_FLAGS) -g -O0 $(SSL_INC) -I$(CJSON_DIR) -Iinc -DUSE_SSL
# CFLAGS		= -Werror -Wextra -Wall -g -fsanitize=thread -O3 -I$(OPENSSL_BUILD_DIR)/include -I$(THIRD_PARTY_PATH)/cJSON -Iinc -DUSE_SSL #-DDEBUG
LDFLAGS 		= $(SSL_LIB) -lm
RELEASE_CFLAGS  = -std=gnu17 $(WARN_FLAGS) -g -O3 $(SSL_INC) -I$(CJSON_DIR) -Iinc -DUSE_SSL
SANITIZE_CFLAGS = -std=gnu17 $(WARN_FLAGS) -g -O1 -fno-omit-frame-pointer -fsanitize=address,undefined -fno-sanitize-recover=undefined $(SSL_INC) -I$(CJSON_DIR) -Iinc -DUSE_SSL
#########

#########
FILES = main parse_arg ssl_al ssl_table conn line_buf server ft_list ft_malloc game time_api config_file log

SRC = $(addsuffix .c, $(FILES))

vpath %.c srcs srcs/parse_arg srcs/server inc srcs/game srcs/time_api srcs/log
#########

OBJ_DIR = objs

#########
THIRD_PARTY_PATH    := third_party
OPENSSL_SRC_DIR     := $(THIRD_PARTY_PATH)/openssl
OPENSSL_INSTALL_DIR := $(THIRD_PARTY_PATH)/openssl_install
OPENSSL_BUILD_DIR   := $(THIRD_PARTY_PATH)/openssl_build
OPENSSL_DIR         ?= $(OPENSSL_BUILD_DIR)

CJSON_DIR := $(THIRD_PARTY_PATH)/cJSON
CJSON_SRC := $(CJSON_DIR)/cJSON.c
CJSON_OBJ := $(OBJ_DIR)/cJSON.o
CJSON_LIB := $(OBJ_DIR)/libcjson.a

WARN_FLAGS	= -Wall -Wextra -Werror
SSL_INC		= -I$(OPENSSL_DIR)/include
SSL_LIB		= -L$(OPENSSL_DIR)/lib -lssl -lcrypto
#########

#########
OBJ = $(addprefix $(OBJ_DIR)/, $(SRC:.c=.o))
DEP = $(addsuffix .d, $(basename $(OBJ)))
#########

#########
$(OBJ_DIR)/%.o: %.c
	@mkdir -p $(@D)
	${CC} -MMD $(CFLAGS) -Isrcs/parse_arg -Isrcs/server -c $< -o $@


all: .gitignore create_cert check_openssl
	$(MAKE) $(NAME) CFLAGS="$(CFLAGS)" LDFLAGS="$(LDFLAGS)"

$(NAME): $(OBJ) $(CJSON_LIB) Makefile
	$(CC) $(CFLAGS) $(OBJ) $(CJSON_LIB) -o $(NAME) $(LDFLAGS) -ldl
	@echo "EVERYTHING DONE  "
#	@./.add_path.sh

$(CJSON_OBJ): $(CJSON_SRC)
	@mkdir -p $(OBJ_DIR)
	$(CC) $(CFLAGS) -c $< -o $@

$(CJSON_LIB): $(CJSON_OBJ)
	ar rcs $@ $<

release: CFLAGS = $(RELEASE_CFLAGS)
release: re
	@echo "RELEASE BUILD DONE  "

clean:
	$(RM) $(OBJ) $(DEP)
	$(RM) -r $(OBJ_DIR)
	@echo "OBJECTS REMOVED   "

fclean: clean
	$(RM) $(NAME)
	cd $(OPENSSL_SRC_DIR) && [ -f Makefile ] && make clean || true
	rm -rf $(OPENSSL_INSTALL_DIR)
	@echo "EVERYTHING REMOVED   "

sanitize: fclean
	$(MAKE) all CFLAGS="$(SANITIZE_CFLAGS)" LDFLAGS="$(SSL_LIB) -lm -fsanitize=address,undefined"

test: $(NAME)
	bash ../tests/server/run_tests.sh

UNIT_DIR        := ../tests/unit
UNITY_SRC       := $(UNIT_DIR)/vendor/unity.c
UNIT_TESTS      := $(wildcard $(UNIT_DIR)/test_*.c)
UNIT_BINS       := $(patsubst $(UNIT_DIR)/%.c,$(OBJ_DIR)/unit/%,$(UNIT_TESTS))
UNIT_CFLAGS     = -std=gnu17 -DUNITY_INCLUDE_DOUBLE $(WARN_FLAGS) -g -O0 $(SSL_INC) -DUSE_SSL -I$(UNIT_DIR)/vendor -I$(CJSON_DIR) -Iinc -Isrcs/parse_arg -Isrcs/server -Isrcs/game -Isrcs/time_api -Isrcs/log
UNIT_LDFLAGS    = $(SSL_LIB) -lm
UNIT_SAN_FLAGS  = -O1 -fno-omit-frame-pointer -fsanitize=address,undefined -fno-sanitize-recover=undefined

# The unit tests #include the server .c files they test, so make cannot see that dependency
# by itself: list every server source as a prerequisite, otherwise `make test-unit` would
# keep running a stale binary after a change in the server.
SRV_SRCS        := $(wildcard srcs/*.c srcs/*/*.c srcs/*/*.h inc/*.c inc/*.h)

$(OBJ_DIR)/unit/%: $(UNIT_DIR)/%.c $(UNITY_SRC) $(SRV_SRCS)
	@mkdir -p $(@D)
	$(CC) $(UNIT_CFLAGS) $< $(UNITY_SRC) inc/ft_malloc.c inc/ft_list.c $(CJSON_SRC) -o $@ $(UNIT_LDFLAGS)

# the handshake unit tests need a certificate; certs/ is not in git, so make one if it is missing
test-unit: create_cert $(UNIT_BINS)
	@for bin in $(UNIT_BINS); do \
		echo "=== Running $$bin ==="; \
		./$$bin || exit 1; \
	done

# Same tests built with AddressSanitizer + UBSan (UBSan aborts). The sanitized binaries are
# removed afterwards so a later plain `make test-unit` cannot pick them up by mistake.
test-unit-sanitize:
	$(RM) $(OBJ_DIR)/unit
	$(MAKE) test-unit UNIT_CFLAGS="$(UNIT_CFLAGS) $(UNIT_SAN_FLAGS)" UNIT_LDFLAGS="$(UNIT_LDFLAGS) -fsanitize=address,undefined"; \
	rc=$$?; $(RM) $(OBJ_DIR)/unit; exit $$rc

re: fclean
	$(MAKE) all CFLAGS="$(CFLAGS)"

.gitignore:
	@if [ ! -f .gitignore ]; then \
		echo ".gitignore not found, creating it..."; \
		echo ".gitignore" >> .gitignore; \
		echo "$(NAME)" >> .gitignore; \
		echo "$(OBJ_DIR)/" >> .gitignore; \
		echo "$(OPENSSL_SRC_DIR)/" >> .gitignore; \
		echo "*.a" >> .gitignore; \
		echo "*.pem" >> .gitignore; \
		echo ".vscode/" >> ../.gitignore; \
		echo ".gitignore" >> ../.gitignore; \
		echo "log.txt" >> ../.gitignore; \
		echo ".gitignore created and updated with entries."; \
	else \
		echo ".gitignore already exists."; \
	fi

.PHONY: all clean fclean re release sanitize test test-unit test-unit-sanitize .gitignore compile_ssl create_cert check_openssl

create_cert:
	@if [ ! -f certs/cert.pem ]; then \
		mkdir -p certs; \
		openssl req -x509 -nodes -days 365 -newkey rsa:2048 -keyout certs/key.pem -out certs/cert.pem -subj "/C=CA/ST=Catalonia/L=Mikasa/O=42/OU=42/CN=localhost"; \
	else \
		echo "Certificate already exists."; \
	fi

compile_ssl:
	@mkdir -p $(THIRD_PARTY_PATH)
	wget -O $(THIRD_PARTY_PATH)/openssl-3.2.1.tar.gz https://www.openssl.org/source/openssl-3.2.1.tar.gz
	rm -rf $(OPENSSL_SRC_DIR)
	tar -xzf $(THIRD_PARTY_PATH)/openssl-3.2.1.tar.gz -C $(THIRD_PARTY_PATH)
	mv $(THIRD_PARTY_PATH)/openssl-3.2.1 $(OPENSSL_SRC_DIR)
	rm -f $(THIRD_PARTY_PATH)/openssl-3.2.1.tar.gz
	cd $(OPENSSL_SRC_DIR) && ./config no-shared --prefix=$(abspath $(OPENSSL_INSTALL_DIR)) && make && make install_sw
	@rm -rf $(OPENSSL_BUILD_DIR)/include $(OPENSSL_BUILD_DIR)/lib
	@mkdir -p $(OPENSSL_BUILD_DIR)/include
	@mkdir -p $(OPENSSL_BUILD_DIR)/lib
	cp $(OPENSSL_INSTALL_DIR)/lib*/libssl.a $(OPENSSL_BUILD_DIR)/lib
	cp $(OPENSSL_INSTALL_DIR)/lib*/libcrypto.a $(OPENSSL_BUILD_DIR)/lib
	cp -r $(OPENSSL_INSTALL_DIR)/include/. $(OPENSSL_BUILD_DIR)/include
	@echo "OPENSSL DONE  "

check_openssl:
	@if [ "$(OPENSSL_DIR)" != "$(OPENSSL_BUILD_DIR)" ]; then \
		echo "✓ Using external OpenSSL at $(OPENSSL_DIR)"; \
	elif [ ! -f "$(OPENSSL_BUILD_DIR)/lib/libssl.a" ] || [ ! -f "$(OPENSSL_BUILD_DIR)/lib/libcrypto.a" ]; then \
		echo "⚠️  OpenSSL libraries incomplete or missing. Rebuilding..."; \
		$(MAKE) compile_ssl; \
	else \
		LIBSSL_SIZE=$$(stat -f%z "$(OPENSSL_BUILD_DIR)/lib/libssl.a" 2>/dev/null || stat -c%s "$(OPENSSL_BUILD_DIR)/lib/libssl.a" 2>/dev/null || echo 0); \
		LIBCRYPTO_SIZE=$$(stat -f%z "$(OPENSSL_BUILD_DIR)/lib/libcrypto.a" 2>/dev/null || stat -c%s "$(OPENSSL_BUILD_DIR)/lib/libcrypto.a" 2>/dev/null || echo 0); \
		if [ "$$LIBSSL_SIZE" -lt 100000 ] || [ "$$LIBCRYPTO_SIZE" -lt 100000 ]; then \
			echo "⚠️  OpenSSL libraries appear corrupted or too small. Rebuilding..."; \
			$(MAKE) compile_ssl; \
		else \
			echo "✓ OpenSSL dependencies OK"; \
		fi; \
	fi


-include $(DEP)
