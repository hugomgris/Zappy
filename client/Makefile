# -=-=-=-=-    COLOURS -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=- #

DEF_COLOR       = \033[0;39m
YELLOW          = \033[0;93m
CYAN            = \033[0;96m
GREEN           = \033[0;92m
BLUE            = \033[0;94m
RED             = \033[0;91m

# -=-=-=-=-    PROJECT -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=- #

NAME            := client
CXX             := c++
PROFILE         ?= debug

# -=-=-=-=-    DIRECTORIES -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=- #

SRCDIR          := srcs
OBJDIR          := .obj/$(PROFILE)
DEPDIR          := .dep/$(PROFILE)
INCDIR          := incs

OPENSSL_DIR     ?= /usr

TEST_DIR        := tests
TEST_OBJDIR     := .test_obj/$(PROFILE)
TEST_DEPDIR     := .test_dep/$(PROFILE)
TEST_BINARY     := run_tests_$(PROFILE)

LIB_DIR         := libs
GTEST_DIR       := $(LIB_DIR)/googletest
GTEST_REPO      := https://github.com/google/googletest.git
GTEST_LIB       := $(GTEST_DIR)/build/lib/libgtest.a
GTEST_MAIN_LIB  := $(GTEST_DIR)/build/lib/libgtest_main.a
GMOCK_LIB       := $(GTEST_DIR)/build/lib/libgmock.a

# -=-=-=-=-    SOURCES -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=- #

MAIN_SRC        := main.cpp
PROT_SRC		:= protocol/MessageParser.cpp protocol/Sender.cpp
AGENT_SRC		:= agent/Behavior.cpp agent/Agent.cpp agent/Navigator.cpp
HELPER_SRC		:= helpers/Parser.cpp helpers/Logger.cpp
NET_SRC			:= net/FrameCodec.cpp net/SecureSocket.cpp net/TcpSocket.cpp net/TlsContext.cpp net/WebsocketClient.cpp
ALL_SRC         := $(MAIN_SRC) $(PROT_SRC) $(AGENT_SRC) $(HELPER_SRC) $(NET_SRC)

SRCS            := $(addprefix $(SRCDIR)/, $(ALL_SRC))
OBJS            := $(addprefix $(OBJDIR)/, $(ALL_SRC:.cpp=.o))
DEPS            := $(addprefix $(DEPDIR)/, $(ALL_SRC:.cpp=.d))

TEST_SRCS       := $(wildcard $(TEST_DIR)/unit/*.cpp) $(wildcard $(TEST_DIR)/integration/*.cpp)
TEST_OBJS       := $(patsubst $(TEST_DIR)/%.cpp,$(TEST_OBJDIR)/%.o,$(TEST_SRCS))
TEST_DEPS       := $(patsubst $(TEST_DIR)/%.cpp,$(TEST_DEPDIR)/%.d,$(TEST_SRCS))

TESTABLE_SRCS   := $(filter-out $(SRCDIR)/main.cpp,$(SRCS))
TESTABLE_OBJS   := $(patsubst $(SRCDIR)/%.cpp,$(OBJDIR)/%.o,$(TESTABLE_SRCS))

# -=-=-=-=-    FLAGS -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=- #

INCLUDES        := -I$(INCDIR) -I$(SRCDIR) -I$(OPENSSL_DIR)/include
DEPFLAGS        := -MMD -MP
GTEST_INCLUDES  := -I$(GTEST_DIR)/googletest/include
GMOCK_INCLUDES  := -I$(GTEST_DIR)/googlemock/include
TEST_INCLUDES   := -I$(TEST_DIR)

COMMON_CXXFLAGS := -std=c++20 -Wall -Wextra -Wnon-virtual-dtor -Werror -pedantic $(INCLUDES) -DOPENSSL_API_COMPAT=30000
DEBUG_CXXFLAGS  := -g3 -O0
RELEASE_CXXFLAGS:= -g -O2 -DNDEBUG

ifeq ($(PROFILE),debug)
    CXXFLAGS := $(COMMON_CXXFLAGS) $(DEBUG_CXXFLAGS)
else ifeq ($(PROFILE),release)
    CXXFLAGS := $(COMMON_CXXFLAGS) $(RELEASE_CXXFLAGS)
else
    $(error Unknown PROFILE='$(PROFILE)'. Use PROFILE=debug or PROFILE=release)
endif

LDFLAGS         := -L$(OPENSSL_DIR)/lib -lssl -lcrypto -ldl -lm -lpthread
ALL_LIBS        :=
TEST_CXXFLAGS   := $(CXXFLAGS) $(GTEST_INCLUDES) $(GMOCK_INCLUDES) $(TEST_INCLUDES)
TEST_LDFLAGS    := -L$(OPENSSL_DIR)/lib -lpthread -lssl -lcrypto -ldl -lm

# -=-=-=-=-    RULES -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=- #

all: $(NAME)

PROFILE_BINARY := $(OBJDIR)/client

$(PROFILE_BINARY): $(OBJS) Makefile
	@echo "Linking client [$(PROFILE)]"
	@$(CXX) $(CXXFLAGS) $(OBJS) -o $@ $(LDFLAGS) $(ALL_LIBS)

# Switching profile must select the right binary without relinking unchanged objects.
$(NAME): $(PROFILE_BINARY) FORCE
	@cmp -s "$(PROFILE_BINARY)" "$@" || cp "$(PROFILE_BINARY)" "$@"

FORCE:
.PHONY: FORCE

$(OBJDIR)/%.o: $(SRCDIR)/%.cpp Makefile
	@mkdir -p $(dir $@)
	@mkdir -p $(dir $(DEPDIR)/$*.d)
	@echo "$(YELLOW)Compiling $<...$(DEF_COLOR)"
	@$(CXX) $(CXXFLAGS) $(DEPFLAGS) -c $< -o $@ -MF $(DEPDIR)/$*.d

run: all
	./$(NAME)

run-client: all
	./$(NAME) -n team1 -p 8674 -h 127.0.0.1

check: re
	valgrind --leak-check=full --show-leak-kinds=definite,indirect --track-origins=yes --num-callers=40 ./$(NAME)

# -=-=-=-=-    TEST TARGETS -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=- #

# Ordinary tests use prepared dependencies and never access the network.
check_gtest:
	@test -f "$(GTEST_LIB)" -a -f "$(GTEST_MAIN_LIB)" -a -f "$(GMOCK_LIB)" || { \
		echo "GoogleTest/Mock is not prepared. Run make deps-gtest explicitly with network access, or provide a prepared GTEST_DIR." >&2; exit 1; }

# Explicit, opt-in setup. Never deletes an incomplete existing checkout.
deps-gtest:
	@set -e; \
	if [ ! -d "$(GTEST_DIR)" ]; then \
		git clone --depth 1 --branch v1.14.0 "$(GTEST_REPO)" "$(GTEST_DIR)"; \
	fi; \
	test -f "$(GTEST_DIR)/CMakeLists.txt" || { echo "Existing GoogleTest directory is incomplete; preserve and inspect it." >&2; exit 1; }; \
	cmake -S "$(GTEST_DIR)" -B "$(GTEST_DIR)/build" -DCMAKE_CXX_STANDARD=20; \
	$(MAKE) -C "$(GTEST_DIR)/build"

$(GTEST_LIB) $(GTEST_MAIN_LIB) $(GMOCK_LIB): | check_gtest
	@test -f "$@"

$(TEST_OBJS): | check_gtest
.PHONY: deps-gtest

test: check_gtest $(TEST_BINARY)
	@echo "$(CYAN)Running tests...$(DEF_COLOR)"
	./$(TEST_BINARY)

test-valgrind: check_gtest $(TEST_BINARY)
	@echo "$(CYAN)Running tests under valgrind...$(DEF_COLOR)"
	valgrind --track-origins=yes --leak-check=full ./$(TEST_BINARY)

ci-test:
	@echo "$(CYAN)Running CI test pipeline [$(PROFILE)]...$(DEF_COLOR)"
	@$(MAKE) PROFILE=$(PROFILE) fclean
	@$(MAKE) PROFILE=$(PROFILE) all
	@$(MAKE) PROFILE=$(PROFILE) test

retest: fclean test

$(TEST_BINARY): $(TESTABLE_OBJS) $(TEST_OBJS) $(CJSON_LIB) $(GTEST_LIB) $(GTEST_MAIN_LIB) $(GMOCK_LIB)
	@echo "$(YELLOW)Linking test binary...$(DEF_COLOR)"
	@$(CXX) -o $@ $(TESTABLE_OBJS) $(TEST_OBJS) $(CJSON_LIB) $(GTEST_MAIN_LIB) $(GTEST_LIB) $(GMOCK_LIB) $(TEST_LDFLAGS)
	@chmod +x $@
	@echo "$(GREEN)Test binary created: $(TEST_BINARY)$(DEF_COLOR)"

$(TEST_OBJDIR)/%.o: $(TEST_DIR)/%.cpp Makefile | $(TEST_OBJDIR) $(TEST_DEPDIR)
	@mkdir -p $(dir $@)
	@mkdir -p $(dir $(TEST_DEPDIR)/$*.d)
	@$(CXX) $(TEST_CXXFLAGS) $(DEPFLAGS) -MF $(TEST_DEPDIR)/$*.d -c $< -o $@
	@echo "$(BLUE)Compiled test: $<$(DEF_COLOR)"

$(TEST_OBJDIR):
	@mkdir -p $(TEST_OBJDIR)/unit $(TEST_OBJDIR)/integration

$(TEST_DEPDIR):
	@mkdir -p $(TEST_DEPDIR)/unit $(TEST_DEPDIR)/integration

# -=-=-=-=-    CLEANING -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=- #

clean:
	@echo "$(RED)Cleaning object files...$(DEF_COLOR)"
	@rm -rf .obj .dep .test_obj .test_dep

fclean: clean
	@echo "$(RED)Cleaning binaries...$(DEF_COLOR)"
	@rm -f $(NAME) $(TEST_BINARY)
	@rm -rf $(TEST_OBJDIR)
	@rm -f $(NAME) run_tests_debug run_tests_release

cleanlibs:
	@echo "$(RED)Cleaning libraries...$(DEF_COLOR)"
	@rm -rf $(LIB_DIR)

re:
	@$(MAKE) fclean
	@$(MAKE) all

-include $(DEPS)
-include $(TEST_DEPS)

.PHONY: all run run-client check clean fclean cleanlibs re test test-valgrind ci-test retest check_gtest

# Dependency-free regression suite for the plain-protocol reply ledger.
REPLY_REGRESSION := $(OBJDIR)/reply_ownership_regression
$(REPLY_REGRESSION): tests/regression/reply_ownership_test.cpp $(TESTABLE_OBJS)
	$(CXX) $(CXXFLAGS) $^ -o $@ $(LDFLAGS)

test-reply-ownership: $(REPLY_REGRESSION)
	./$(REPLY_REGRESSION)

.PHONY: test-reply-ownership

# Linux/WSL paired test: real server direction oracle + client steering.
BROADCAST_REGRESSION := $(OBJDIR)/broadcast_steering_regression
BROADCAST_ORACLE := $(OBJDIR)/broadcast_server_oracle.o
BROADCAST_SERVER_DEPS := $(wildcard ../server/srcs/game/*.h ../server/srcs/server/*.h ../server/srcs/time_api/*.h ../server/srcs/parse_arg/*.h ../server/srcs/log/*.h ../server/inc/*.h)

$(BROADCAST_ORACLE): ../server/srcs/game/game.c $(BROADCAST_SERVER_DEPS) Makefile
	@mkdir -p $(dir $@)
	$(CC) -std=gnu17 -Wall -Wextra -Werror -g -O0 -ffunction-sections -fdata-sections -I../server/inc -I../server/third_party/cJSON -I../server/srcs/parse_arg -I../server/srcs/server -c $< -o $@

$(BROADCAST_REGRESSION): tests/regression/broadcast_steering_test.cpp $(OBJDIR)/agent/Navigator.o $(OBJDIR)/helpers/Logger.o $(BROADCAST_ORACLE) Makefile
	$(CXX) $(CXXFLAGS) $(filter-out Makefile,$^) -o $@ -Wl,--gc-sections -lm -pthread

test-broadcast-steering: $(BROADCAST_REGRESSION)
	./$(BROADCAST_REGRESSION)

.PHONY: test-broadcast-steering

# Dependency-free displacement/rally recovery suite.
DISPLACEMENT_REGRESSION := $(OBJDIR)/displacement_recovery_regression
$(DISPLACEMENT_REGRESSION): tests/regression/displacement_recovery_test.cpp tests/regression/displacement_cases.hpp $(TESTABLE_OBJS)
	$(CXX) $(CXXFLAGS) $(filter-out %.hpp,$^) -o $@ $(LDFLAGS)

test-displacement-recovery: $(DISPLACEMENT_REGRESSION)
	./$(DISPLACEMENT_REGRESSION)

.PHONY: test-displacement-recovery

# Dependency-free hatch timing suite, with a test-only child-launch override.
HATCH_REGRESSION := $(OBJDIR)/hatch_timing_regression
$(HATCH_REGRESSION): tests/regression/hatch_timing_test.cpp tests/regression/hatch_cases.hpp $(TESTABLE_OBJS)
	$(CXX) $(CXXFLAGS) $(filter-out %.hpp,$^) -o $@ $(LDFLAGS)

test-hatch-timing: $(HATCH_REGRESSION)
	./$(HATCH_REGRESSION)

.PHONY: test-hatch-timing

PIPELINE_REGRESSION := $(OBJDIR)/pipeline_regression
$(PIPELINE_REGRESSION): tests/regression/pipeline_test.cpp tests/regression/pipeline_cases.hpp $(TESTABLE_OBJS)
	$(CXX) $(CXXFLAGS) $(filter-out %.hpp,$^) -o $@ $(LDFLAGS)

test-pipeline: $(PIPELINE_REGRESSION)
	./$(PIPELINE_REGRESSION)

.PHONY: test-pipeline
