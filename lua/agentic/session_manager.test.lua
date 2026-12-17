--- @diagnostic disable: invisible, missing-fields, assign-type-mismatch, cast-local-type, param-type-mismatch
local assert = require("tests.helpers.assert")
local spy = require("tests.helpers.spy")

local AgentModes = require("agentic.acp.agent_modes")
local Logger = require("agentic.utils.logger")
local SessionManager = require("agentic.session_manager")
local SessionStarter = require("agentic.session_starter")
local Theme = require("agentic.theme")
local ToolBlockBorder = require("agentic.ui.tool_block_border")
local ToolCallBlocks = require("agentic.ui.tool_call_blocks")

--- @return agentic.SessionManager manager
local function new_test_manager()
    local Config = require("agentic.config")
    local AgentInstance = require("agentic.acp.agent_instance")
    local agent = AgentInstance.get_instance(Config.provider)
    return SessionManager:new(
        agent,
        Config.provider,
        function() end,
        function() end
    )
end

--- @param manager agentic.SessionManager
--- @param spec agentic.SessionStartSpec
--- @param callback fun(session: agentic.SessionManager, err: agentic.acp.ACPError|nil)|nil
--- @return agentic.SessionStartAttempt|nil attempt
local function start_test_manager(manager, spec, callback)
    local attempt
    attempt = SessionStarter.start(manager.agent, spec, function(is_replaying)
        return manager:prepare_start(spec, is_replaying)
    end, function(result, start_err)
        manager:complete_start(spec, result, start_err, callback)
    end)
    return attempt
end

--- @param mode_id string
--- @return agentic.acp.CurrentModeUpdate
local function mode_update(mode_id)
    return { sessionUpdate = "current_mode_update", currentModeId = mode_id }
end

describe("agentic.SessionManager", function()
    describe("_on_session_update: current_mode_update", function()
        --- @type TestStub
        local notify_stub
        --- @type TestSpy
        local render_header_spy
        --- @type TestSpy
        local refresh_spy
        --- @type agentic.SessionManager
        local session
        --- @type integer
        local test_bufnr

        before_each(function()
            notify_stub = spy.stub(Logger, "notify")
            render_header_spy = spy.new(function() end)
            refresh_spy = spy.new(function() end)
            test_bufnr = vim.api.nvim_create_buf(false, true)

            local legacy_modes = AgentModes:new()
            legacy_modes:set_modes({
                availableModes = {
                    { id = "plan", name = "Plan", description = "Planning" },
                    { id = "code", name = "Code", description = "Coding" },
                },
                currentModeId = "plan",
            })

            session = {
                config_options = {
                    legacy_agent_modes = legacy_modes,
                    get_mode_name = function(_self, mode_id)
                        local mode = legacy_modes:get_mode(mode_id)
                        return mode and mode.name or nil
                    end,
                },
                widget = {
                    render_header = render_header_spy,
                    schedule_header_refresh = refresh_spy,
                    buf_nrs = { chat = test_bufnr },
                    get_visible_tab_id = function() end,
                },
                _on_session_update = SessionManager._on_session_update,
                _set_mode_to_chat_header = SessionManager._set_mode_to_chat_header,
            } --[[@as agentic.SessionManager]]
        end)

        after_each(function()
            notify_stub:revert()
            vim.api.nvim_buf_delete(test_bufnr, { force = true })
        end)

        it("updates state, re-renders header, notifies user", function()
            session:_on_session_update(mode_update("code"))

            assert.equal(
                "code",
                session.config_options.legacy_agent_modes.current_mode_id
            )

            assert.spy(render_header_spy).was.called(1)
            assert.equal("chat", render_header_spy.calls[1][2])
            assert.equal("Mode: Code", render_header_spy.calls[1][3])
            assert.spy(refresh_spy).was.called(1)

            assert.spy(notify_stub).was.called(1)
            assert.equal("Mode changed to: code", notify_stub.calls[1][1])
            assert.equal(vim.log.levels.INFO, notify_stub.calls[1][2])
        end)

        it("rejects invalid mode and keeps current state", function()
            session:_on_session_update(mode_update("nonexistent"))

            assert.equal(
                "plan",
                session.config_options.legacy_agent_modes.current_mode_id
            )
            assert.spy(render_header_spy).was.called(0)
            assert.spy(refresh_spy).was.called(0)

            assert.spy(notify_stub).was.called(1)
            assert.equal(vim.log.levels.WARN, notify_stub.calls[1][2])
        end)
    end)

    describe("_on_session_update: config_option_update", function()
        --- @type TestSpy
        local render_header_spy
        --- @type TestSpy
        local refresh_spy
        --- @type agentic.SessionManager
        local session
        --- @type integer
        local test_bufnr
        --- @type TestStub
        local keymap_stub

        before_each(function()
            render_header_spy = spy.new(function() end)
            refresh_spy = spy.new(function() end)
            test_bufnr = vim.api.nvim_create_buf(false, true)

            local AgentConfigOptions =
                require("agentic.acp.agent_config_options")
            local BufHelpers = require("agentic.utils.buf_helpers")
            keymap_stub = spy.stub(BufHelpers, "multi_keymap_set")

            local config_opts = AgentConfigOptions:new({ chat = test_bufnr }, {
                set_mode = function() end,
                set_model = function() end,
                set_thought_level = function() end,
            })

            session = {
                config_options = config_opts,
                widget = {
                    render_header = render_header_spy,
                    schedule_header_refresh = refresh_spy,
                    buf_nrs = { chat = test_bufnr },
                    get_visible_tab_id = function() end,
                },
                _on_session_update = SessionManager._on_session_update,
                _set_mode_to_chat_header = SessionManager._set_mode_to_chat_header,
                _handle_new_config_options = SessionManager._handle_new_config_options,
            } --[[@as agentic.SessionManager]]
        end)

        after_each(function()
            keymap_stub:revert()
            vim.api.nvim_buf_delete(test_bufnr, { force = true })
        end)

        it("sets config options and updates header on mode", function()
            --- @type agentic.acp.ConfigOptionsUpdate
            local update = {
                sessionUpdate = "config_option_update",
                configOptions = {
                    {
                        id = "mode-1",
                        category = "mode",
                        currentValue = "plan",
                        description = "Mode",
                        name = "Mode",
                        options = {
                            {
                                value = "plan",
                                name = "Plan",
                                description = "",
                            },
                        },
                    },
                },
            }

            session:_on_session_update(update)

            assert.is_not_nil(session.config_options.mode)
            assert.equal("plan", session.config_options.mode.currentValue)
            assert.spy(render_header_spy).was.called(1)
            assert.equal("Mode: Plan", render_header_spy.calls[1][3])
            assert.spy(refresh_spy).was.called(1)
        end)
    end)

    describe("_start_spinner_if_generating", function()
        --- @type TestSpy
        local start_spy
        --- @type agentic.SessionManager
        local session

        before_each(function()
            start_spy = spy.new(function() end)
            session = {
                is_generating = false,
                _unanswered_prompts = 0,
                status_animation = { start = start_spy },
                _start_spinner = SessionManager._start_spinner,
            } --[[@as agentic.SessionManager]]
        end)

        it("skips spinner when no user turn is active (opener case)", function()
            session:_start_spinner("generating")

            assert.spy(start_spy).was.called(0)
        end)

        it("starts spinner when a user turn is active", function()
            session.is_generating = true

            session:_start_spinner("generating")

            assert.spy(start_spy).was.called(1)
            assert.equal("generating", start_spy.calls[1][2])
        end)
    end)

    describe("FileChangedShell autocommand", function()
        local Child = require("tests.helpers.child")
        local child = Child:new()

        before_each(function()
            child.setup()
        end)

        after_each(function()
            child.stop()
        end)

        it("sets fcs_choice to reload when FileChangedShell fires", function()
            child.v.fcs_choice = ""
            child.api.nvim_exec_autocmds("FileChangedShell", {
                group = "AgenticCleanup",
                pattern = "*",
            })

            assert.equal("reload", child.v.fcs_choice)
        end)
    end)

    describe("can_submit_prompt", function()
        --- @type TestStub
        local get_instance_stub
        --- @type TestStub
        local notify_stub
        --- @type TestStub
        local schedule_stub
        --- @type TestStub
        local health_check_stub

        --- @type fun()[]
        local schedule_queue = {}

        local function flush_schedule()
            while #schedule_queue > 0 do
                local fn = table.remove(schedule_queue, 1)
                fn()
            end
        end

        before_each(function()
            local AgentInstance = require("agentic.acp.agent_instance")
            local ACPHealth = require("agentic.acp.acp_health")
            local Config = require("agentic.config")

            notify_stub = spy.stub(Logger, "notify")
            schedule_queue = {}
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function(fn)
                table.insert(schedule_queue, fn)
            end)
            health_check_stub = spy.stub(ACPHealth, "check_configured_provider")
            health_check_stub:returns(true)
            get_instance_stub = spy.stub(AgentInstance, "get_instance")
            get_instance_stub:invokes(function(provider_name, callback)
                --- @type agentic.acp.ACPClient
                local fake = {}
                fake.state = "ready"
                fake.provider_config = {
                    name = provider_name or "Test",
                    initial_model = nil,
                    default_mode = nil,
                }
                fake.agent_info = {}
                function fake:when_ready(on_ready, _on_failure)
                    vim.schedule(function()
                        on_ready(fake)
                    end)
                end
                function fake:create_session(_h, cb)
                    cb({
                        sessionId = "test-session",
                        configOptions = nil,
                        modes = nil,
                        models = nil,
                    })
                end
                function fake:cancel_session() end
                if callback then
                    callback(fake)
                end
                return fake
            end)
            Config.provider = "TestProvider"
        end)

        after_each(function()
            notify_stub:revert()
            schedule_stub:revert()
            health_check_stub:revert()
            get_instance_stub:revert()

            local SessionRegistry = require("agentic.session_registry")
            for _, session in ipairs(SessionRegistry.list()) do
                SessionRegistry.destroy(session.session_key)
            end
        end)

        it("returns false when connection error occurred", function()
            local session = new_test_manager()
            flush_schedule()
            session.session_id = "test-session" --[[@as string]]
            session._connection_error = true

            local result = session:can_submit_prompt()

            assert.is_false(result)
            assert.spy(notify_stub).was.called()
            local msg = notify_stub.calls[1][1]
            assert.truthy(msg:match("[Cc]onnection"))
        end)
    end)

    describe("on_session_ready", function()
        --- @type TestStub
        local get_instance_stub
        --- @type TestStub
        local notify_stub
        --- @type TestStub
        local schedule_stub
        --- @type TestStub
        local health_check_stub
        local agent_state
        local invoke_agent_callback
        local create_response
        local create_error

        --- @type fun()[]
        local schedule_queue = {}

        local function flush_schedule()
            while #schedule_queue > 0 do
                local fn = table.remove(schedule_queue, 1)
                fn()
            end
        end

        before_each(function()
            local AgentInstance = require("agentic.acp.agent_instance")
            local ACPHealth = require("agentic.acp.acp_health")
            local Config = require("agentic.config")

            notify_stub = spy.stub(Logger, "notify")
            schedule_queue = {}
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function(fn)
                table.insert(schedule_queue, fn)
            end)
            health_check_stub = spy.stub(ACPHealth, "check_configured_provider")
            health_check_stub:returns(true)
            agent_state = "ready"
            invoke_agent_callback = true
            create_response = {
                sessionId = "test-session",
                configOptions = nil,
                modes = nil,
                models = nil,
            }
            create_error = nil
            get_instance_stub = spy.stub(AgentInstance, "get_instance")
            get_instance_stub:invokes(function(provider_name, callback)
                --- @type agentic.acp.ACPClient
                local fake = {}
                fake.state = agent_state
                fake.provider_config = {
                    name = provider_name or "Test",
                    initial_model = nil,
                    default_mode = nil,
                }
                fake.agent_info = {}
                function fake:when_ready(on_ready, on_failure)
                    vim.schedule(function()
                        if
                            agent_state == "error"
                            or agent_state == "disconnected"
                        then
                            if on_failure then
                                on_failure({
                                    code = -32000,
                                    message = agent_state,
                                })
                            end
                        else
                            on_ready(fake)
                        end
                    end)
                end
                function fake:create_session(_h, cb)
                    cb(create_response, create_error)
                end
                function fake:cancel_session() end
                if callback and invoke_agent_callback then
                    callback(fake)
                end
                return fake
            end)
            Config.provider = "TestProvider"
        end)

        after_each(function()
            notify_stub:revert()
            schedule_stub:revert()
            health_check_stub:revert()
            get_instance_stub:revert()

            local SessionRegistry = require("agentic.session_registry")
            for _, session in ipairs(SessionRegistry.list()) do
                SessionRegistry.destroy(session.session_key)
            end
        end)

        it("queues the callback via schedule when session_id exists", function()
            local session = new_test_manager()
            flush_schedule()
            session.session_id = "ready-session" --[[@as string]]

            local callback_called = false
            local received_session = nil
            session:on_session_ready(function(s)
                callback_called = true
                received_session = s
            end)

            -- Queued via vim.schedule, so not called yet
            assert.is_false(callback_called)

            flush_schedule()

            assert.is_true(callback_called)
            assert.equal(session, received_session)
        end)

        it("queues callback when session_id is nil", function()
            local session = new_test_manager()
            -- Never flushed: session_id stays nil, so the callback must queue

            local callback_called = false
            session:on_session_ready(function()
                callback_called = true
            end)

            assert.is_false(callback_called)
            assert.equal(1, #session._session_ready_callbacks)
        end)

        it("fires the failure callback when session creation fails", function()
            create_response = nil
            create_error = { message = "creation failed" }
            local session = new_test_manager()
            local ready_spy = spy.new(function() end)
            local failure_spy = spy.new(function() end)

            session:on_session_ready(ready_spy, failure_spy)
            start_test_manager(session, { kind = "new" })
            flush_schedule()

            assert.spy(ready_spy).was.called(0)
            assert.spy(failure_spy).was.called_with(session)
            assert.equal(0, #session._session_ready_callbacks)
        end)

        it("ignores a cached-client error callback after destroy", function()
            agent_state = "error"
            local session = new_test_manager()

            session:destroy()

            assert.has_no_errors(function()
                flush_schedule()
            end)
            assert.is_false(session._connection_error)
        end)

        it("ignores a deferred connection error after destroy", function()
            agent_state = "error"
            invoke_agent_callback = false
            local session = new_test_manager()

            session:destroy()

            assert.has_no_errors(function()
                flush_schedule()
            end)
            assert.is_false(session._connection_error)
        end)

        it("ignores an already-ready callback after destroy", function()
            local session = new_test_manager()
            flush_schedule()
            session.session_id = "ready-session" --[[@as string]]
            local ready_spy = spy.new(function() end)
            session:on_session_ready(ready_spy)

            session:destroy()
            flush_schedule()

            assert.spy(ready_spy).was.called(0)
        end)
    end)

    describe("_agent_name", function()
        local Config = require("agentic.config")

        after_each(function()
            Config.agent_name = nil
        end)

        it("asks agent_name for the name of the session's ACP id", function()
            Config.agent_name = function(session_id)
                return session_id == "acp-1" and "calm-otter" or nil
            end

            assert.equal(
                "calm-otter",
                SessionManager._agent_name({ session_id = "acp-1" })
            )
        end)

        it(
            "has none before the session has an id, or without agent_name",
            function()
                Config.agent_name = function()
                    return "calm-otter"
                end
                assert.is_nil(SessionManager._agent_name({}))

                Config.agent_name = nil
                assert.is_nil(
                    SessionManager._agent_name({ session_id = "acp-1" })
                )
            end
        )

        it(
            "reports a failing agent_name and keeps the provider's name",
            function()
                local notify_stub = spy.stub(Logger, "notify")
                Config.agent_name = function()
                    error("boom")
                end

                local name =
                    SessionManager._agent_name({ session_id = "acp-1" })
                notify_stub:revert()

                assert.is_nil(name)
                assert.equal(1, #notify_stub.calls)
            end
        )
    end)

    describe("_handle_connection_error", function()
        --- @type TestStub
        local get_instance_stub
        --- @type TestStub
        local notify_stub
        --- @type TestStub
        local schedule_stub
        --- @type TestStub
        local health_check_stub

        before_each(function()
            local AgentInstance = require("agentic.acp.agent_instance")
            local ACPHealth = require("agentic.acp.acp_health")
            local Config = require("agentic.config")

            notify_stub = spy.stub(Logger, "notify")
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function() end)
            health_check_stub = spy.stub(ACPHealth, "check_configured_provider")
            health_check_stub:returns(true)
            get_instance_stub = spy.stub(AgentInstance, "get_instance")
            get_instance_stub:invokes(function(provider_name, callback)
                --- @type agentic.acp.ACPClient
                local fake = {}
                fake.state = "ready"
                fake.provider_config = {
                    name = provider_name or "Test",
                    initial_model = nil,
                    default_mode = nil,
                }
                fake.agent_info = {}
                function fake:create_session(_h, cb)
                    cb({
                        sessionId = "test-session",
                        configOptions = nil,
                        modes = nil,
                        models = nil,
                    })
                end
                function fake:cancel_session() end
                if callback then
                    callback(fake)
                end
                return fake
            end)
            Config.provider = "TestProvider"
        end)

        after_each(function()
            notify_stub:revert()
            schedule_stub:revert()
            health_check_stub:revert()
            get_instance_stub:revert()

            local SessionRegistry = require("agentic.session_registry")
            for _, session in ipairs(SessionRegistry.list()) do
                SessionRegistry.destroy(session.session_key)
            end
        end)

        it("clears session_ready_callbacks", function()
            local session = new_test_manager()
            -- Stays uninitialized: schedule is a no-op here
            session:on_session_ready(function() end)
            assert.equal(1, #session._session_ready_callbacks)

            session:_handle_connection_error()

            assert.equal(0, #session._session_ready_callbacks)
            assert.is_true(session._connection_error)
        end)

        it("leaves state and UI unchanged after destroy", function()
            local stop_spy = spy.new(function() end)
            local write_spy = spy.new(function() end)
            local callbacks = { function() end }
            local session = {
                _destroyed = true,
                _connection_error = false,
                _session_ready_callbacks = callbacks,
                is_generating = true,
                _unanswered_prompts = 0,
                status_animation = { stop = stop_spy },
                message_writer = { write_message = write_spy },
                agent = { provider_config = { name = "TestProvider" } },
                _handle_connection_error = SessionManager._handle_connection_error,
            } --[[@as agentic.SessionManager]]

            session:_handle_connection_error()

            assert.is_false(session._connection_error)
            assert.equal(callbacks, session._session_ready_callbacks)
            assert.is_true(session.is_generating)
            assert.spy(stop_spy).was.called(0)
            assert.spy(write_spy).was.called(0)
        end)
    end)

    describe("history_to_send consumption", function()
        --- @type TestStub
        local get_instance_stub
        --- @type TestStub
        local notify_stub
        --- @type TestStub
        local schedule_stub
        --- @type TestStub
        local health_check_stub

        --- @type fun()[]
        local schedule_queue = {}

        local function flush_schedule()
            while #schedule_queue > 0 do
                local fn = table.remove(schedule_queue, 1)
                fn()
            end
        end

        before_each(function()
            local AgentInstance = require("agentic.acp.agent_instance")
            local ACPHealth = require("agentic.acp.acp_health")
            local Config = require("agentic.config")

            notify_stub = spy.stub(Logger, "notify")
            schedule_queue = {}
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function(fn)
                table.insert(schedule_queue, fn)
            end)
            health_check_stub = spy.stub(ACPHealth, "check_configured_provider")
            health_check_stub:returns(true)
            get_instance_stub = spy.stub(AgentInstance, "get_instance")
            get_instance_stub:invokes(function(provider_name, callback)
                --- @type agentic.acp.ACPClient
                local fake = {}
                fake.state = "ready"
                fake.provider_config = {
                    name = provider_name or "Test",
                    initial_model = nil,
                    default_mode = nil,
                }
                fake.agent_info = {}
                function fake:create_session(_h, cb)
                    cb({
                        sessionId = "test-session",
                        configOptions = nil,
                        modes = nil,
                        models = nil,
                    })
                end
                function fake:cancel_session() end
                function fake:send_prompt() end
                if callback then
                    callback(fake)
                end
                return fake
            end)
            Config.provider = "TestProvider"
        end)

        after_each(function()
            notify_stub:revert()
            schedule_stub:revert()
            health_check_stub:revert()
            get_instance_stub:revert()

            local SessionRegistry = require("agentic.session_registry")
            for _, session in ipairs(SessionRegistry.list()) do
                SessionRegistry.destroy(session.session_key)
            end
        end)

        it("prepends history on first submit and clears it", function()
            local session = new_test_manager()
            flush_schedule()
            session.session_id = "test-session" --[[@as string]]

            local SessionRegistry = require("agentic.session_registry")
            -- Registering by hand, so set the key too: invariant is
            -- `sessions[k].session_key == k`, and teardown destroys by key.
            session.session_key = 1
            SessionRegistry.sessions[1] = session

            --- @type agentic.ui.ChatHistory.Message[]
            local history = {
                {
                    type = "user",
                    text = "old msg",
                    timestamp = os.time(),
                    provider_name = "P",
                },
            }
            session.history_to_send = history

            local submitted_prompt = nil
            session.agent.send_prompt = function(_self, _sid, prompt)
                submitted_prompt = prompt
            end

            session:_handle_input_submit("new question")

            assert.is_nil(session.history_to_send)

            -- Restored history plus the new question
            assert.is_not_nil(submitted_prompt)
            assert.truthy(#submitted_prompt >= 2)
        end)
    end)

    describe("_on_session_update: on_session_update hook", function()
        local Config = require("agentic.config")
        --- @type TestStub
        local schedule_stub

        before_each(function()
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function(fn)
                fn()
            end)
        end)

        after_each(function()
            schedule_stub:revert()
            Config.hooks = Config.hooks or {}
            Config.hooks.on_session_update = nil
        end)

        --- @return agentic.SessionManager
        local function make_session()
            return {
                session_id = "session-1",
                session_key = 3,
                widget = {
                    get_visible_tab_id = function()
                        return 42
                    end,
                },
                _is_restoring_session = false,
                todo_list = { render = function() end },
                message_writer = {
                    write_restoring_message = function() end,
                    write_message_chunk = function() end,
                },
                chat_history = {
                    add_message = function() end,
                    append_agent_text = function() end,
                },
                status_animation = { start = function() end },
                agent = { provider_config = { name = "Test" } },
                is_generating = true,
                _unanswered_prompts = 0,
                _on_session_update = SessionManager._on_session_update,
                _start_spinner = SessionManager._start_spinner,
            } --[[@as agentic.SessionManager]]
        end

        it("fires for regular updates", function()
            local hook_spy = spy.new(function() end)
            Config.hooks = Config.hooks or {}
            Config.hooks.on_session_update = function(data)
                hook_spy(data)
            end

            local session = make_session()
            session:_on_session_update({
                sessionUpdate = "agent_message_chunk",
                content = { type = "text", text = "hello" },
            })

            assert.spy(hook_spy).was.called(1)
            local data = hook_spy.calls[1][1]
            assert.equal("session-1", data.session_id)
            assert.equal(42, data.tab_page_id)
            assert.equal("agent_message_chunk", data.update.sessionUpdate)
        end)

        it("does not fire during session restore replay", function()
            local hook_spy = spy.new(function() end)
            Config.hooks = Config.hooks or {}
            Config.hooks.on_session_update = function(data)
                hook_spy(data)
            end

            local session = make_session()
            session:_on_session_update({
                sessionUpdate = "agent_message_chunk",
                content = { type = "text", text = "replayed" },
            }, true)

            assert.spy(hook_spy).was.called(0)
        end)
    end)

    describe("config-change header refresh wiring", function()
        --- @type TestStub
        local get_instance_stub
        --- @type TestStub
        local notify_stub
        --- @type TestStub
        local schedule_stub
        --- @type TestStub
        local health_check_stub
        --- @type TestStub
        local config_options_new_stub
        --- @type agentic.acp.AgentConfigOptions.Callbacks
        local captured_callbacks

        before_each(function()
            local AgentInstance = require("agentic.acp.agent_instance")
            local ACPHealth = require("agentic.acp.acp_health")
            local AgentConfigOptions =
                require("agentic.acp.agent_config_options")
            local Config = require("agentic.config")

            notify_stub = spy.stub(Logger, "notify")
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function() end)
            health_check_stub = spy.stub(ACPHealth, "check_configured_provider")
            health_check_stub:returns(true)

            local real_new = AgentConfigOptions.new
            config_options_new_stub = spy.stub(AgentConfigOptions, "new")
            config_options_new_stub:invokes(function(s, buffers, callbacks)
                captured_callbacks = callbacks
                return real_new(s, buffers, callbacks)
            end)

            get_instance_stub = spy.stub(AgentInstance, "get_instance")
            get_instance_stub:invokes(function(provider_name, callback)
                --- @type agentic.acp.ACPClient
                local fake = {}
                fake.state = "ready"
                fake.provider_config = {
                    name = provider_name or "Test",
                    initial_model = nil,
                    default_mode = nil,
                }
                fake.agent_info = {}
                function fake:create_session(_h, cb)
                    cb({
                        sessionId = "test-session",
                        configOptions = nil,
                        modes = nil,
                        models = nil,
                    })
                end
                function fake:cancel_session() end
                if callback then
                    callback(fake)
                end
                return fake
            end)
            Config.provider = "TestProvider"
        end)

        after_each(function()
            notify_stub:revert()
            schedule_stub:revert()
            health_check_stub:revert()
            get_instance_stub:revert()
            config_options_new_stub:revert()

            local SessionRegistry = require("agentic.session_registry")
            for _, session in ipairs(SessionRegistry.list()) do
                SessionRegistry.destroy(session.session_key)
            end
        end)

        it("schedules a refresh from on_config_options_applied", function()
            local session = new_test_manager()
            local refresh_spy = spy.new(function() end)
            session.widget.schedule_header_refresh = refresh_spy

            captured_callbacks.on_config_options_applied()

            assert.spy(refresh_spy).was.called(1)
        end)

        it("schedules a refresh from on_set_mode_success", function()
            local session = new_test_manager()
            local refresh_spy = spy.new(function() end)
            session.widget.schedule_header_refresh = refresh_spy

            captured_callbacks.on_set_mode_success("plan")

            assert.spy(refresh_spy).was.called(1)
        end)
    end)

    describe("_on_session_update: usage_update", function()
        local SessionState = require("agentic.acp.session_state")
        --- @type TestSpy
        local refresh_spy
        --- @type TestSpy
        local render_header_spy
        --- @type agentic.SessionManager
        local session

        before_each(function()
            refresh_spy = spy.new(function() end)
            render_header_spy = spy.new(function() end)

            local legacy_modes = AgentModes:new()
            legacy_modes:set_modes({
                availableModes = {
                    { id = "plan", name = "Plan", description = "Planning" },
                    { id = "code", name = "Code", description = "Coding" },
                },
                currentModeId = "plan",
            })

            local config_options = {
                legacy_agent_modes = legacy_modes,
                mode = nil,
                set_options = function(self, config_options_update)
                    self.mode = config_options_update[1]
                end,
                get_model_id = function(_self)
                    return nil
                end,
                get_mode_id = function(self)
                    return self.mode and self.mode.currentValue or nil
                end,
                get_mode_name = function(_self, mode_id)
                    local mode = legacy_modes:get_mode(mode_id)
                    return mode and mode.name or mode_id
                end,
            }

            session = {
                session_id = "session-1",
                session_key = 3,
                _is_restoring_session = false,
                config_options = config_options,
                session_state = SessionState:new(config_options, "Test"),
                widget = {
                    schedule_header_refresh = refresh_spy,
                    render_header = render_header_spy,
                    get_visible_tab_id = function()
                        return 7
                    end,
                },
                agent = { provider_config = { name = "Test" } },
                _on_session_update = SessionManager._on_session_update,
                _set_mode_to_chat_header = SessionManager._set_mode_to_chat_header,
                _handle_new_config_options = SessionManager._handle_new_config_options,
            } --[[@as agentic.SessionManager]]
        end)

        it("feeds used/size into session_state", function()
            session:_on_session_update({
                sessionUpdate = "usage_update",
                used = 1000,
                size = 200000,
            })

            assert.equal(1000, session.session_state:get_context_used_raw())
            assert.equal(200000, session.session_state:get_context_size_raw())
        end)

        it("schedules a header refresh", function()
            session:_on_session_update({
                sessionUpdate = "usage_update",
                used = 10,
                size = 20,
            })

            assert.spy(refresh_spy).was.called(1)
        end)

        it("schedules a header refresh for config_option_update", function()
            session:_on_session_update({
                sessionUpdate = "config_option_update",
                configOptions = {
                    {
                        id = "mode-1",
                        category = "mode",
                        currentValue = "plan",
                        description = "Mode",
                        name = "Mode",
                        options = {
                            {
                                value = "plan",
                                name = "Plan",
                                description = "",
                            },
                        },
                    },
                },
            })

            assert.spy(refresh_spy).was.called(1)
        end)

        it("schedules a header refresh for current_mode_update", function()
            session:_on_session_update({
                sessionUpdate = "current_mode_update",
                currentModeId = "code",
            })

            assert.spy(refresh_spy).was.called(1)
        end)
    end)

    describe("_on_session_update: user_message_chunk", function()
        --- @type TestSpy
        local write_message_spy

        --- @type TestSpy
        local write_restoring_message_spy

        --- @type agentic.SessionManager
        local session

        before_each(function()
            write_message_spy = spy.new(function() end)
            write_restoring_message_spy = spy.new(function() end)

            session = {
                _is_restoring_session = false,
                message_writer = {
                    write_message = write_message_spy,
                    write_restoring_message = write_restoring_message_spy,
                },
                agent = { provider_config = { name = "test-provider" } },
                chat_history = { add_message = spy.new(function() end) },
                widget = { get_visible_tab_id = function() end },
                _on_session_update = SessionManager._on_session_update,
            } --[[@as agentic.SessionManager]]
        end)

        it("ignores chunk when _is_restoring_session is false", function()
            session:_on_session_update({
                sessionUpdate = "user_message_chunk",
                content = { type = "text", text = "hello" },
            })

            assert.spy(write_message_spy).was.called(0)
            assert.spy(write_restoring_message_spy).was.called(0)
        end)

        it("renders replay chunks as formatted messages", function()
            session:_on_session_update({
                sessionUpdate = "user_message_chunk",
                content = { type = "text", text = "hello" },
            }, true)

            assert.spy(write_restoring_message_spy).was.called(1)
            assert.spy(write_message_spy).was.called(0)
            local message = write_restoring_message_spy.calls[1][2]
            assert.truthy(message.content.text:match("hello"))

            assert.spy(session.chat_history.add_message).was.called(1)
            local added = session.chat_history.add_message.calls[1][2] --- @diagnostic disable-line: undefined-field
            assert.equal("user", added.type)
            assert.equal("hello", added.text)
        end)
    end)

    describe("on_tool_call_update: buffer reload", function()
        local Config = require("agentic.config")
        local DiffPreview = require("agentic.ui.diff_preview")
        --- @type TestStub
        local checktime_stub
        --- @type TestStub
        local schedule_stub
        --- @type TestStub
        local cleanup_suggestion_buffer_stub
        --- @type TestStub|nil
        local debug_stub
        --- @type integer[]
        local created_buffers
        --- @type TestSpy|nil
        local restore_keymaps_spy

        --- @param tool_call_blocks table<string, table>
        --- @return agentic.SessionManager
        local function make_session(tool_call_blocks)
            return {
                session_id = "session-1",
                session_key = 3,
                widget = {
                    get_visible_tab_id = function()
                        return 42
                    end,
                },
                message_writer = {
                    update_tool_call_block = function() end,
                    tool_call_blocks = tool_call_blocks,
                },
                permission_manager = {
                    pending = {},
                    has_pending = function()
                        return false
                    end,
                    remove_request_by_tool_call_id = function() end,
                },
                status_animation = { start = function() end },
                is_generating = true,
                _unanswered_prompts = 0,
                _start_spinner = SessionManager._start_spinner,
                _reload_edited_file = SessionManager._reload_edited_file,
                _reveal_subagent_tool_call = function() end,
                _refresh_subagent_footer = function() end,
                diff_coordinator = {
                    clear = function() end,
                    diff_state = {},
                },
                _on_tool_call = function() end,
                chat_history = {
                    update_tool_call = function() end,
                    add_message = function() end,
                },
            } --[[@as agentic.SessionManager]]
        end

        before_each(function()
            debug_stub = nil
            restore_keymaps_spy = nil
            created_buffers = {}
            checktime_stub = spy.stub(vim.cmd, "checktime")
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function(fn)
                fn()
            end)
            cleanup_suggestion_buffer_stub =
                spy.stub(DiffPreview, "cleanup_suggestion_buffer")
        end)

        after_each(function()
            if debug_stub then
                debug_stub:revert()
            end
            if restore_keymaps_spy then
                restore_keymaps_spy:revert()
                restore_keymaps_spy = nil
            end
            checktime_stub:revert()
            schedule_stub:revert()
            cleanup_suggestion_buffer_stub:revert()
            Config.hooks = Config.hooks or {}
            Config.hooks.on_file_edit = nil
            for _, bufnr in ipairs(created_buffers) do
                if vim.api.nvim_buf_is_valid(bufnr) then
                    vim.api.nvim_buf_delete(bufnr, { force = true })
                end
            end
        end)

        it("calls checktime for each file-mutating kind", function()
            for _, kind in ipairs({
                "edit",
                "create",
                "write",
                "delete",
                "move",
            }) do
                checktime_stub:reset()
                local tc_id = "tc-" .. kind
                local session = make_session({
                    [tc_id] = { kind = kind, status = "in_progress" },
                })

                SessionManager._on_tool_call_update(
                    session,
                    { tool_call_id = tc_id, status = "completed" }
                )

                assert.spy(checktime_stub).was.called(1)
            end
        end)

        it("cleans up only its coordinator-owned suggestion", function()
            local session = make_session({
                ["tc-1"] = {
                    kind = "edit",
                    status = "in_progress",
                    file_path = "/tmp/owned.lua",
                },
            })

            SessionManager._on_tool_call_update(
                session,
                { tool_call_id = "tc-1", status = "completed" }
            )

            assert
                .spy(cleanup_suggestion_buffer_stub).was
                .called_with("/tmp/owned.lua", session.diff_coordinator.diff_state)
        end)

        it("keeps the diff preview for in-progress updates", function()
            local clear_spy = spy.new(function() end)
            local session = make_session({
                ["tc-1"] = { kind = "edit", status = "in_progress" },
            })
            session.diff_coordinator.clear = clear_spy

            SessionManager._on_tool_call_update(
                session,
                { tool_call_id = "tc-1", status = "in_progress" }
            )

            assert.spy(clear_spy).was.called(0)
        end)

        it(
            "clears a refreshed permission-cleared preview before acceptance",
            function()
                cleanup_suggestion_buffer_stub:revert()

                local DiffCoordinator = require("agentic.ui.diff_coordinator")
                local HunkNavigation = require("agentic.ui.hunk_navigation")
                local file_path = "/tmp/agentic-completed-new-file-"
                    .. tostring(vim.uv.hrtime())
                    .. ".lua"
                local tool_call_id = "tc-new-file"
                local tracker = {
                    tool_call_id = tool_call_id,
                    kind = "edit",
                    status = "in_progress",
                    file_path = file_path,
                    diff = { changed_pairs = {} },
                }
                local session = make_session({ [tool_call_id] = tracker })
                local current_winid = vim.api.nvim_get_current_win()
                local original_bufnr = vim.api.nvim_get_current_buf()
                local suggestion_bufnr
                local permission_callback

                session.diff_coordinator = DiffCoordinator:new(
                    { buf_nrs = {} } --[[@as agentic.ui.ChatWidget]],
                    session.message_writer --[[@as agentic.ui.MessageWriter]]
                )
                session.diff_coordinator.show = function() end
                session.permission_manager.add_request = function(
                    _self,
                    _request,
                    callback
                )
                    permission_callback = callback
                end
                session.status_animation.stop = function() end
                local function show_suggestion()
                    DiffPreview._show_new_file_diff({
                        file_path = file_path,
                        diff = { changed_pairs = {} },
                        state = session.diff_coordinator.diff_state,
                        get_winid = function(bufnr)
                            suggestion_bufnr = bufnr
                            vim.api.nvim_win_set_buf(current_winid, bufnr)
                            return current_winid
                        end,
                    }, { "return true" })
                end

                show_suggestion()
                local handlers = SessionManager._build_handlers(session)
                handlers.on_request_permission({
                    toolCall = { toolCallId = tool_call_id },
                    options = {},
                }, function() end)
                assert.is_not_nil(permission_callback)
                permission_callback("allow_once")
                show_suggestion()
                local real_bufnr = vim.fn.bufadd(file_path)
                vim.fn.bufload(real_bufnr)
                restore_keymaps_spy = spy.on(HunkNavigation, "restore_keymaps")

                SessionManager._on_tool_call_update(session, {
                    tool_call_id = tool_call_id,
                    status = "completed",
                })

                local suggestion_is_valid = suggestion_bufnr ~= nil
                    and vim.api.nvim_buf_is_valid(suggestion_bufnr)
                local displayed_bufnr = vim.api.nvim_win_get_buf(current_winid)
                local displayed_name =
                    vim.api.nvim_buf_get_name(displayed_bufnr)
                local restored_owner = restore_keymaps_spy:called_with(
                    suggestion_bufnr,
                    session.diff_coordinator.diff_state
                )

                pcall(vim.api.nvim_win_set_buf, current_winid, original_bufnr)
                if suggestion_bufnr then
                    pcall(
                        vim.api.nvim_buf_delete,
                        suggestion_bufnr,
                        { force = true }
                    )
                end
                if displayed_bufnr ~= original_bufnr then
                    pcall(
                        vim.api.nvim_buf_delete,
                        displayed_bufnr,
                        { force = true }
                    )
                end

                assert.is_false(suggestion_is_valid)
                assert.is_true(restored_owner)
                assert.is_nil(session.diff_coordinator.diff_state.preview_bufnr)
                assert.is_nil(session.diff_coordinator.diff_state.preview_winid)
                assert.equal(real_bufnr, displayed_bufnr)
                assert.equal(
                    vim.fn.fnamemodify(file_path, ":t"),
                    vim.fn.fnamemodify(displayed_name, ":t")
                )
            end
        )
        it(
            "removes pending permission on failed and completed tool-call updates",
            function()
                for _, status in ipairs({ "failed", "completed" }) do
                    local remove_calls = {}
                    local session = make_session({
                        ["tc-" .. status] = {
                            kind = "edit",
                            status = "in_progress",
                        },
                    })
                    session.permission_manager.remove_request_by_tool_call_id = function(
                        _self,
                        id
                    )
                        table.insert(remove_calls, id)
                    end

                    SessionManager._on_tool_call_update(session, {
                        tool_call_id = "tc-" .. status,
                        status = status,
                    })

                    assert.equal(1, #remove_calls)
                    assert.equal("tc-" .. status, remove_calls[1])
                end
            end
        )

        it(
            "does not remove pending permission on non-terminal updates",
            function()
                local remove_calls = {}
                local session = make_session({
                    ["tc-prog"] = { kind = "edit", status = "pending" },
                })
                session.permission_manager.remove_request_by_tool_call_id = function(
                    _self,
                    id
                )
                    table.insert(remove_calls, id)
                end

                SessionManager._on_tool_call_update(session, {
                    tool_call_id = "tc-prog",
                    status = "in_progress",
                })

                assert.equal(0, #remove_calls)
            end
        )

        it("does not call checktime for failed tool calls", function()
            local session = make_session({
                ["tc-1"] = { kind = "edit", status = "in_progress" },
            })

            SessionManager._on_tool_call_update(
                session,
                { tool_call_id = "tc-1", status = "failed" }
            )

            assert.spy(checktime_stub).was.called(0)
        end)

        it("does not call checktime for non-mutating kinds", function()
            local session = make_session({
                ["tc-1"] = { kind = "read", status = "in_progress" },
            })

            SessionManager._on_tool_call_update(
                session,
                { tool_call_id = "tc-1", status = "completed" }
            )

            assert.spy(checktime_stub).was.called(0)
        end)

        it("does not call checktime when tracker is missing", function()
            debug_stub = spy.stub(Logger, "debug")
            local session = make_session({})

            SessionManager._on_tool_call_update(
                session,
                { tool_call_id = "tc-missing", status = "completed" }
            )

            assert.spy(checktime_stub).was.called(0)
        end)

        it(
            "invokes on_file_edit hook for file-mutating tool calls with absolute path and bufnr",
            function()
                local hook_spy = spy.new(function() end)
                Config.hooks = Config.hooks or {}
                Config.hooks.on_file_edit = function(data)
                    hook_spy(data)
                end

                local test_bufnr = vim.api.nvim_create_buf(false, true)
                created_buffers[#created_buffers + 1] = test_bufnr
                local abs_path =
                    vim.fn.fnamemodify("./tests/fixtures/edit_hook.lua", ":p")
                vim.api.nvim_buf_set_name(test_bufnr, abs_path)

                local session = make_session({
                    ["tc-1"] = {
                        kind = "edit",
                        status = "in_progress",
                        file_path = abs_path,
                    },
                })

                SessionManager._on_tool_call_update(
                    session,
                    { tool_call_id = "tc-1", status = "completed" }
                )

                assert.spy(hook_spy).was.called(1)
                local data = hook_spy.calls[1][1]
                assert.equal(abs_path, data.filepath)
                assert.equal("session-1", data.session_id)
                assert.equal(3, data.session_key)
                assert.equal(42, data.tab_page_id)
                assert.equal(test_bufnr, data.bufnr)
            end
        )

        it(
            "invokes on_file_edit with nil bufnr when file is not loaded",
            function()
                local hook_spy = spy.new(function() end)
                Config.hooks = Config.hooks or {}
                Config.hooks.on_file_edit = function(data)
                    hook_spy(data)
                end

                local unloaded_path = "/tmp/agentic-unloaded-"
                    .. tostring(vim.loop.hrtime())

                local session = make_session({
                    ["tc-1"] = {
                        kind = "edit",
                        status = "in_progress",
                        file_path = unloaded_path,
                    },
                })

                SessionManager._on_tool_call_update(
                    session,
                    { tool_call_id = "tc-1", status = "completed" }
                )

                assert.spy(hook_spy).was.called(1)
                local data = hook_spy.calls[1][1]
                assert.equal(unloaded_path, data.filepath)
                assert.is_nil(data.bufnr)
            end
        )

        it(
            "does not invoke on_file_edit when tracker has no file_path",
            function()
                local hook_spy = spy.new(function() end)
                Config.hooks = Config.hooks or {}
                Config.hooks.on_file_edit = function(data)
                    hook_spy(data)
                end

                local session = make_session({
                    ["tc-1"] = { kind = "edit", status = "in_progress" },
                })

                SessionManager._on_tool_call_update(
                    session,
                    { tool_call_id = "tc-1", status = "completed" }
                )

                assert.spy(hook_spy).was.called(0)
            end
        )

        it(
            "does not invoke on_file_edit during session restore replay",
            function()
                local hook_spy = spy.new(function() end)
                Config.hooks = Config.hooks or {}
                Config.hooks.on_file_edit = function(data)
                    hook_spy(data)
                end

                local session = make_session({
                    ["tc-1"] = {
                        kind = "edit",
                        status = "in_progress",
                        file_path = "/tmp/restore-replay.lua",
                    },
                })
                SessionManager._on_tool_call_update(
                    session,
                    { tool_call_id = "tc-1", status = "completed" },
                    true
                )

                assert.spy(hook_spy).was.called(0)
            end
        )

        it(
            "invokes on_file_edit with nil bufnr when buffer exists but is not loaded",
            function()
                local hook_spy = spy.new(function() end)
                Config.hooks = Config.hooks or {}
                Config.hooks.on_file_edit = function(data)
                    hook_spy(data)
                end

                local abs_path = vim.fn.fnamemodify(
                    "./tests/fixtures/unloaded_hook.lua",
                    ":p"
                )
                local test_bufnr = vim.fn.bufadd(abs_path)
                created_buffers[#created_buffers + 1] = test_bufnr
                assert.is_false(vim.api.nvim_buf_is_loaded(test_bufnr))

                local session = make_session({
                    ["tc-1"] = {
                        kind = "edit",
                        status = "in_progress",
                        file_path = abs_path,
                    },
                })

                SessionManager._on_tool_call_update(
                    session,
                    { tool_call_id = "tc-1", status = "completed" }
                )

                assert.spy(hook_spy).was.called(1)
                local data = hook_spy.calls[1][1]
                assert.equal(abs_path, data.filepath)
                assert.is_nil(data.bufnr)
            end
        )

        it(
            "does not invoke on_file_edit for non-file-mutating tool calls",
            function()
                local hook_spy = spy.new(function() end)
                Config.hooks = Config.hooks or {}
                Config.hooks.on_file_edit = function(data)
                    hook_spy(data)
                end

                local session = make_session({
                    ["tc-1"] = {
                        kind = "read",
                        status = "in_progress",
                        file_path = "/tmp/foo.lua",
                    },
                })

                SessionManager._on_tool_call_update(
                    session,
                    { tool_call_id = "tc-1", status = "completed" }
                )

                assert.spy(hook_spy).was.called(0)
            end
        )
    end)

    describe("_handle_input_submit /new while generating", function()
        it("allows /new even when is_generating is true", function()
            local SessionRegistry = require("agentic.session_registry")
            local replace_stub = spy.stub(SessionRegistry, "replace")
            local close_todos_spy = spy.new(function() end)

            --- @type agentic.SessionManager
            local session = {
                is_generating = true,
                _unanswered_prompts = 0,
                todo_list = { close_if_all_completed = close_todos_spy },
                provider_name = "claude-acp",
                agent = {},
                _on_new_session = function(current)
                    SessionRegistry.replace(
                        current,
                        current.provider_name,
                        { kind = "new" },
                        { agent = current.agent }
                    )
                end,
                _handle_input_submit = SessionManager._handle_input_submit,
                _refresh_subagent_footer = function() end,
            } --[[@as agentic.SessionManager]]

            local result = session:_handle_input_submit("/new")

            assert.is_true(result)
            assert.spy(replace_stub).was.called(1)
            assert.spy(close_todos_spy).was.called(0)
            replace_stub:revert()
        end)
    end)

    describe("_handle_input_submit /clear", function()
        local ChatHistory = require("agentic.ui.chat_history")
        local MessageWriter = require("agentic.ui.message_writer")
        --- @type TestStub
        local schedule_stub
        --- @type integer
        local chat_buf
        --- @type fun(response: table|nil, err: table|nil)|nil
        local send_prompt_callback

        before_each(function()
            send_prompt_callback = nil
            chat_buf = vim.api.nvim_create_buf(false, true)
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function(fn)
                fn()
            end)
        end)

        after_each(function()
            schedule_stub:revert()
            vim.api.nvim_buf_delete(chat_buf, { force = true })
        end)

        --- A session with a real chat buffer that already holds one exchange.
        --- @return agentic.SessionManager
        local function make_session()
            local empty = {
                is_empty = function()
                    return true
                end,
            }
            local session = {
                session_id = "session-1",
                is_generating = false,
                _unanswered_prompts = 0,
                _is_first_message = false,
                chat_history = ChatHistory:new(),
                message_writer = MessageWriter:new(chat_buf),
                todo_list = { close_if_all_completed = function() end },
                code_selection = empty,
                file_list = empty,
                diagnostics_list = empty,
                status_animation = {
                    start = function() end,
                    stop = function() end,
                },
                widget = { get_visible_tab_id = function() end },
                agent = {
                    provider_config = { name = "TestProvider" },
                    send_prompt = function(_self, _sid, _prompt, callback)
                        send_prompt_callback = callback
                    end,
                },
                can_submit_prompt = function()
                    return true
                end,
                _handle_input_submit = SessionManager._handle_input_submit,
                _refresh_subagent_footer = function() end,
            }
            setmetatable(session, { __index = SessionManager })
            --- @cast session agentic.SessionManager
            session:_handle_input_submit("hello")
            --- @diagnostic disable-next-line: need-check-nil
            send_prompt_callback({ stopReason = "end_turn" }, nil)
            return session
        end

        --- @return string
        local function chat_text()
            return table.concat(
                vim.api.nvim_buf_get_lines(chat_buf, 0, -1, false),
                "\n"
            )
        end

        it("empties the chat once the agent has cleared its context", function()
            local session = make_session()
            assert.is_true(chat_text():find("hello", 1, true) ~= nil)

            session:_handle_input_submit("/clear")
            --- @diagnostic disable-next-line: need-check-nil
            send_prompt_callback({ stopReason = "end_turn" }, nil)

            assert.equal("", chat_text())
            assert.equal({}, session.chat_history.messages)
        end)

        it("keeps the chat when the /clear turn fails", function()
            local session = make_session()

            session:_handle_input_submit("/clear")
            --- @diagnostic disable-next-line: need-check-nil
            send_prompt_callback(nil, { code = -1, message = "boom" })

            assert.is_true(chat_text():find("hello", 1, true) ~= nil)
        end)

        it("keeps the chat after any other prompt", function()
            make_session()

            assert.is_true(chat_text():find("hello", 1, true) ~= nil)
        end)
    end)

    describe("a prompt sent while a turn runs", function()
        --- @type TestStub
        local schedule_stub
        --- @type fun(response: table|nil, err: table|nil)[]
        local answers
        --- @type TestSpy
        local animation_stop

        before_each(function()
            answers = {}
            animation_stop = spy.new(function() end)
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function(fn)
                fn()
            end)
        end)

        after_each(function()
            schedule_stub:revert()
        end)

        --- @return agentic.SessionManager
        local function make_session()
            local empty = {
                is_empty = function()
                    return true
                end,
            }
            local session = {
                session_id = "session-1",
                is_generating = false,
                _unanswered_prompts = 0,
                _is_first_message = false,
                chat_history = { add_message = function() end },
                message_writer = {
                    write_message = function() end,
                    write_finish_message = function() end,
                },
                todo_list = { close_if_all_completed = function() end },
                code_selection = empty,
                file_list = empty,
                diagnostics_list = empty,
                status_animation = {
                    start = function() end,
                    stop = animation_stop,
                },
                widget = { get_visible_tab_id = function() end },
                agent = {
                    provider_config = { name = "TestProvider" },
                    send_prompt = function(_self, _sid, _prompt, callback)
                        answers[#answers + 1] = callback
                    end,
                },
                can_submit_prompt = function()
                    return true
                end,
                _refresh_subagent_footer = function() end,
            }
            setmetatable(session, { __index = SessionManager })
            --- @cast session agentic.SessionManager
            return session
        end

        it(
            "keeps the turn generating when the earlier prompt is answered",
            function()
                local session = make_session()
                session:_handle_input_submit("first")
                session:_handle_input_submit("second")

                answers[1]({ stopReason = "end_turn" }, nil)

                assert.is_true(session.is_generating)
                assert.spy(animation_stop).was.called(0)
            end
        )

        it(
            "keeps the turn generating when the latest prompt is answered first",
            function()
                local session = make_session()
                session:_handle_input_submit("first")
                session:_handle_input_submit("second")

                answers[2](
                    nil,
                    { code = -1, message = "prompt already running" }
                )

                assert.is_true(session.is_generating)
                assert.spy(animation_stop).was.called(0)
            end
        )

        it("ends the turn when every prompt is answered", function()
            local session = make_session()
            session:_handle_input_submit("first")
            session:_handle_input_submit("second")

            answers[1]({ stopReason = "end_turn" }, nil)
            answers[2]({ stopReason = "end_turn" }, nil)

            assert.is_false(session.is_generating)
            assert.spy(animation_stop).was.called(1)
        end)
    end)

    describe("send_prompt callback ignores stale session", function()
        --- @type TestStub
        local schedule_stub
        --- @type fun()[]
        local schedule_queue

        before_each(function()
            schedule_queue = {}
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function(fn)
                table.insert(schedule_queue, fn)
            end)
        end)

        after_each(function()
            schedule_stub:revert()
        end)

        it("does not write finish message if session_id changed", function()
            local write_message_spy = spy.new(function() end)

            --- @type fun(response: table|nil, err: table|nil)|nil
            local captured_callback = nil

            --- @type agentic.SessionManager
            local session = {
                session_id = "original-session",
                session_key = 3,
                widget = {
                    get_visible_tab_id = function()
                        return 1
                    end,
                },
                is_generating = false,
                _unanswered_prompts = 0,
                _connection_error = false,
                _is_restoring_session = false,
                _is_first_message = false,
                history_to_send = nil,
                chat_history = {
                    title = "",
                    add_message = function() end,
                },
                todo_list = { close_if_all_completed = function() end },
                code_selection = {
                    is_empty = function()
                        return true
                    end,
                },
                file_list = {
                    is_empty = function()
                        return true
                    end,
                },
                diagnostics_list = {
                    is_empty = function()
                        return true
                    end,
                },
                message_writer = { write_message = write_message_spy },
                status_animation = {
                    start = function() end,
                    stop = function() end,
                },
                agent = {
                    provider_config = { name = "TestProvider" },
                    send_prompt = function(_self, _sid, _prompt, callback)
                        captured_callback = callback
                    end,
                },
                can_submit_prompt = function()
                    return true
                end,
                _handle_input_submit = SessionManager._handle_input_submit,
                _refresh_subagent_footer = function() end,
            } --[[@as agentic.SessionManager]]

            session:_handle_input_submit("hello")

            assert.is_not_nil(captured_callback)

            -- Drop the user-message write, so only finish writes are counted
            write_message_spy:reset()

            -- Cancel/restore/new session lands while the prompt is in flight
            session.session_id = "new-session"

            if captured_callback then
                captured_callback(nil, nil)
            end

            while #schedule_queue > 0 do
                local fn = table.remove(schedule_queue, 1)
                fn()
            end

            assert.spy(write_message_spy).was.called(0)
        end)
    end)

    describe("initial thought_level wiring", function()
        local AgentConfigOptions = require("agentic.acp.agent_config_options")

        --- @type TestStub
        local get_instance_stub
        --- @type TestStub
        local notify_stub
        --- @type TestStub
        local schedule_stub
        --- @type TestStub
        local health_check_stub
        --- @type TestStub
        local set_initial_thought_level_stub

        --- @type fun()[]
        local schedule_queue = {}

        local function flush_schedule()
            while #schedule_queue > 0 do
                local fn = table.remove(schedule_queue, 1)
                fn()
            end
        end

        before_each(function()
            local AgentInstance = require("agentic.acp.agent_instance")
            local ACPHealth = require("agentic.acp.acp_health")
            local Config = require("agentic.config")

            notify_stub = spy.stub(Logger, "notify")
            schedule_queue = {}
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function(fn)
                table.insert(schedule_queue, fn)
            end)
            health_check_stub = spy.stub(ACPHealth, "check_configured_provider")
            health_check_stub:returns(true)
            set_initial_thought_level_stub =
                spy.stub(AgentConfigOptions, "set_initial_thought_level")
            get_instance_stub = spy.stub(AgentInstance, "get_instance")
            get_instance_stub:invokes(function(provider_name, callback)
                --- @type agentic.acp.ACPClient
                local fake = {}
                fake.state = "ready"
                fake.provider_config = {
                    name = provider_name or "Test",
                    initial_model = nil,
                    default_mode = nil,
                    default_thought_level = "max",
                }
                fake.agent_info = {}
                function fake:when_ready(on_ready, _on_failure)
                    vim.schedule(function()
                        on_ready(fake)
                    end)
                end
                function fake:create_session(_h, cb)
                    cb({
                        sessionId = "test-session",
                        configOptions = nil,
                        modes = nil,
                        models = nil,
                    })
                end
                function fake:cancel_session() end
                if callback then
                    callback(fake)
                end
                return fake
            end)
            Config.provider = "TestProvider"
        end)

        after_each(function()
            notify_stub:revert()
            schedule_stub:revert()
            health_check_stub:revert()
            get_instance_stub:revert()
            set_initial_thought_level_stub:revert()

            local SessionRegistry = require("agentic.session_registry")
            for _, session in ipairs(SessionRegistry.list()) do
                SessionRegistry.destroy(session.session_key)
            end
        end)

        it(
            "applies default_thought_level when no model change is triggered",
            function()
                local session = new_test_manager()
                start_test_manager(session, { kind = "new" })
                flush_schedule()

                assert.equal(1, set_initial_thought_level_stub.call_count)
                local call = set_initial_thought_level_stub.calls[1]
                -- call[1] self, call[2] target_value; no handler arg
                assert.equal("max", call[2])
                assert.equal(2, call.n)
            end
        )
    end)

    describe("_build_handlers: on_request_permission", function()
        local Config = require("agentic.config")
        --- @type TestStub
        local schedule_stub
        --- @type TestSpy
        local hook_spy
        --- @type agentic.SessionManager
        local session

        before_each(function()
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function(fn)
                fn()
            end)
            hook_spy = spy.new(function() end)
            Config.hooks = Config.hooks or {}
            Config.hooks.on_request_permission = nil

            session = {
                session_id = "test-session-123",
                session_key = 3,
                widget = {
                    get_visible_tab_id = function()
                        return 1
                    end,
                },
                message_writer = {
                    write_message = function() end,
                },
                status_animation = {
                    stop = function() end,
                    start = function() end,
                },
                permission_manager = {
                    has_pending = function()
                        return false
                    end,
                    add_request = function() end,
                },
                diff_coordinator = {
                    show = function() end,
                    clear = function() end,
                },
                _on_session_update = function() end,
                _on_tool_call = function() end,
                _on_tool_call_update = function() end,
                _reveal_subagent_tool_call = function() end,
                _build_handlers = SessionManager._build_handlers,
            } --[[@as agentic.SessionManager]]
        end)

        after_each(function()
            schedule_stub:revert()
            Config.hooks.on_request_permission = nil
        end)

        it("invokes on_request_permission hook with correct payload", function()
            Config.hooks.on_request_permission = function(data)
                hook_spy(data)
            end

            local handlers = session:_build_handlers()
            local mock_request = {
                sessionId = "test-session-123",
                toolCall = {
                    toolCallId = "tool-1",
                    kind = "edit",
                    title = "Edit file",
                },
                options = {
                    {
                        optionId = "allow_once",
                        name = "Allow Once",
                        kind = "allow_once",
                    },
                },
            }
            local mock_callback = function() end

            handlers.on_request_permission(mock_request, mock_callback)

            assert.spy(hook_spy).was.called(1)
            local data = hook_spy.calls[1][1]
            assert.equal("test-session-123", data.session_id)
            assert.equal(3, data.session_key)
            assert.equal(1, data.tab_page_id)
            assert.equal(mock_request, data.request)
        end)

        it("answers a request that lands after destroy", function()
            -- The only handler where "return early" is not a no-op: it owes a
            -- JSON-RPC response, and the provider subprocess is shared across every
            -- session (ADR 0004), so an unanswered request outlives its session.
            ---@diagnostic disable-next-line: invisible
            session._destroyed = true

            local handlers = session:_build_handlers()
            local callback_spy = spy.new(function() end)

            handlers.on_request_permission({
                sessionId = "test-session-123",
                toolCall = { toolCallId = "tool-1", kind = "edit" },
                options = {},
            }, callback_spy --[[@as function]])

            assert.spy(callback_spy).was.called(1)
            assert.is_nil(callback_spy.calls[1][1])
        end)

        it("does not fail when hook is not configured", function()
            Config.hooks.on_request_permission = nil

            local handlers = session:_build_handlers()
            local mock_request = {
                sessionId = "test-session-123",
                toolCall = { toolCallId = "tool-1", kind = "edit" },
                options = {},
            }
            local mock_callback = function() end

            -- No assertion: a raise here fails the case
            handlers.on_request_permission(mock_request, mock_callback)
        end)

        it(
            "drops every handler after destroy and answers permission",
            function()
                local write_spy = spy.new(function() end)
                local update_spy = spy.new(function() end)
                local tool_spy = spy.new(function() end)
                local tool_update_spy = spy.new(function() end)
                local permission_spy = spy.new(function() end)
                session._destroyed = true
                session.message_writer.write_message = write_spy
                session._on_session_update = update_spy
                session._on_tool_call = tool_spy
                session._on_tool_call_update = tool_update_spy

                local handlers = session:_build_handlers()
                handlers.on_error({ message = "late" })
                handlers.on_session_update({ sessionUpdate = "late" })
                handlers.on_tool_call({})
                handlers.on_tool_call_update({})
                handlers.on_request_permission({
                    sessionId = "test-session-123",
                    toolCall = { toolCallId = "tool-1", kind = "edit" },
                    options = {},
                }, permission_spy --[[@as function]])

                assert.spy(write_spy).was.called(0)
                assert.spy(update_spy).was.called(0)
                assert.spy(tool_spy).was.called(0)
                assert.spy(tool_update_spy).was.called(0)
                assert.spy(permission_spy).was.called(1)
                assert.is_nil(permission_spy.calls[1][1])
            end
        )
    end)

    describe("destroy", function()
        it("is idempotent and marks destroyed before UI teardown", function()
            local session
            local widget_destroy_spy = spy.new(function()
                assert.is_true(session._destroyed)
            end)
            local writer_destroy_spy = spy.new(function() end)
            session = {
                _destroyed = false,
                is_generating = false,
                _unanswered_prompts = 0,
                widget = { destroy = widget_destroy_spy },
                message_writer = { destroy = writer_destroy_spy },
                destroy = SessionManager.destroy,
            } --[[@as agentic.SessionManager]]

            session:destroy()
            session:destroy()

            assert.spy(widget_destroy_spy).was.called(1)
            assert.spy(writer_destroy_spy).was.called(1)
        end)
    end)

    describe("hook payloads: session identity", function()
        local Config = require("agentic.config")
        local SessionRegistry = require("agentic.session_registry")
        --- @type TestStub
        local get_instance_stub
        --- @type TestStub
        local health_check_stub
        --- @type TestStub
        local notify_stub
        --- @type TestStub
        local schedule_stub
        --- @type TestSpy
        local hook_spy
        --- @type table<integer, boolean>
        local baseline_tabs

        before_each(function()
            local AgentInstance = require("agentic.acp.agent_instance")
            local ACPHealth = require("agentic.acp.acp_health")

            baseline_tabs = {}
            for _, tabpage in ipairs(vim.api.nvim_list_tabpages()) do
                baseline_tabs[tabpage] = true
            end

            notify_stub = spy.stub(Logger, "notify")
            -- Inline, not queued: `Hooks.invoke` defers every payload through
            -- `vim.schedule`. Animation frames use `vim.defer_fn`, so nothing
            -- here re-enters.
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function(fn)
                fn()
            end)
            health_check_stub = spy.stub(ACPHealth, "check_configured_provider")
            health_check_stub:returns(true)

            -- No ready callback: `SessionManager:new` would otherwise drive a real
            -- `session/new`, and this block only needs the widget.
            get_instance_stub = spy.stub(AgentInstance, "get_instance")
            get_instance_stub:invokes(function(provider_name)
                --- @type agentic.acp.ACPClient
                local fake = {}
                fake.state = "ready"
                fake.provider_config = { name = provider_name or "Test" }
                fake.agent_info = {}
                function fake:when_ready(_on_ready, _on_failure) end
                function fake:cancel_session() end
                return fake
            end)

            hook_spy = spy.new(function() end)
            Config.hooks = Config.hooks or {}
            Config.hooks.on_session_update = function(data)
                hook_spy(data)
            end
        end)

        after_each(function()
            Config.hooks.on_session_update = nil

            for _, session in ipairs(SessionRegistry.list()) do
                SessionRegistry.destroy(session.session_key)
            end

            for _, tabpage in ipairs(vim.api.nvim_list_tabpages()) do
                if
                    not baseline_tabs[tabpage]
                    and vim.api.nvim_tabpage_is_valid(tabpage)
                then
                    vim.cmd(
                        "tabclose " .. vim.api.nvim_tabpage_get_number(tabpage)
                    )
                end
            end

            notify_stub:revert()
            schedule_stub:revert()
            health_check_stub:revert()
            get_instance_stub:revert()
        end)

        --- @return agentic.SessionManager
        local function create_session()
            local session = SessionRegistry.create()
            assert.is_not_nil(session)
            return session --[[@as agentic.SessionManager]]
        end

        --- @param session agentic.SessionManager
        --- @return agentic.UserConfig.SessionUpdateData
        local function fire_update(session)
            session:_on_session_update({
                sessionUpdate = "session_info_update",
            })
            return hook_spy.calls[#hook_spy.calls][1]
        end

        it("reports the registry key and the visible tabpage", function()
            local session = create_session()
            SessionRegistry.show_session(session.session_key)

            local data = fire_update(session)

            assert.equal(session.session_key, data.session_key)
            assert.equal(vim.api.nvim_get_current_tabpage(), data.tab_page_id)
        end)

        it(
            "keeps session_key stable across hide, show and tab switches",
            function()
                local session = create_session()
                local key = session.session_key

                local hidden = fire_update(session)
                assert.equal(key, hidden.session_key)
                assert.is_nil(hidden.tab_page_id)

                SessionRegistry.show_session(key)
                local shown = fire_update(session)
                assert.equal(key, shown.session_key)
                assert.equal(
                    vim.api.nvim_get_current_tabpage(),
                    shown.tab_page_id
                )

                -- Direct widget call: `SessionRegistry` exposes only
                -- `show_session`, no hide entry point.
                session.widget:hide()
                local rehidden = fire_update(session)
                assert.equal(key, rehidden.session_key)
                assert.is_nil(rehidden.tab_page_id)

                SessionRegistry.show_session(key)
                local reshown = fire_update(session)
                assert.equal(key, reshown.session_key)
                assert.equal(
                    vim.api.nvim_get_current_tabpage(),
                    reshown.tab_page_id
                )

                vim.cmd("tabnew")
                local tab2 = vim.api.nvim_get_current_tabpage()
                SessionRegistry.show_session(key)

                local moved = fire_update(session)
                assert.equal(key, moved.session_key)
                assert.equal(tab2, moved.tab_page_id)
            end
        )

        it("distinguishes two background sessions by key", function()
            local first = create_session()
            local second = create_session()

            local first_data = fire_update(first)
            local second_data = fire_update(second)

            assert.is_not.equal(first_data.session_key, second_data.session_key)
            assert.equal(first.session_key, first_data.session_key)
            assert.equal(second.session_key, second_data.session_key)
            assert.is_nil(first_data.tab_page_id)
            assert.is_nil(second_data.tab_page_id)
        end)
    end)

    describe("_handle_input_submit: placement and title", function()
        local Config = require("agentic.config")
        --- @type TestStub
        local schedule_stub
        --- @type fun()[]
        local schedule_queue
        --- @type fun(response: table|nil, err: table|nil)|nil
        local send_prompt_callback
        --- @type integer|nil
        local widget_tab

        before_each(function()
            schedule_queue = {}
            send_prompt_callback = nil
            widget_tab = 11
            schedule_stub = spy.stub(vim, "schedule")
            schedule_stub:invokes(function(fn)
                table.insert(schedule_queue, fn)
            end)
        end)

        after_each(function()
            schedule_stub:revert()
            Config.hooks = Config.hooks or {}
            Config.hooks.on_prompt_submit = nil
            Config.hooks.on_response_complete = nil
        end)

        local function flush_schedule()
            while #schedule_queue > 0 do
                local fn = table.remove(schedule_queue, 1)
                fn()
            end
        end

        --- @return agentic.SessionManager
        local function make_session()
            return {
                session_id = "session-1",
                session_key = 7,
                is_generating = false,
                _unanswered_prompts = 0,
                _connection_error = false,
                _is_restoring_session = false,
                _is_first_message = false,
                history_to_send = nil,
                chat_history = {
                    title = "",
                    add_message = function() end,
                },
                todo_list = {
                    close_if_all_completed = function() end,
                    clear = function() end,
                },
                code_selection = {
                    is_empty = function()
                        return true
                    end,
                    clear = function() end,
                },
                file_list = {
                    is_empty = function()
                        return true
                    end,
                    clear = function() end,
                },
                diagnostics_list = {
                    is_empty = function()
                        return true
                    end,
                    clear = function() end,
                },
                message_writer = {
                    write_message = function() end,
                    write_finish_message = function() end,
                    destroy = function() end,
                },
                status_animation = {
                    start = function() end,
                    stop = function() end,
                },
                widget = {
                    get_visible_tab_id = function()
                        return widget_tab
                    end,
                    destroy = function() end,
                },
                agent = {
                    provider_config = { name = "TestProvider" },
                    send_prompt = function(_self, _sid, _prompt, callback)
                        send_prompt_callback = callback
                    end,
                },
                can_submit_prompt = function()
                    return true
                end,
                destroy = SessionManager.destroy,
                _handle_input_submit = SessionManager._handle_input_submit,
                _refresh_subagent_footer = function() end,
            } --[[@as agentic.SessionManager]]
        end

        --- @return agentic.UserConfig.ResponseCompleteData
        local function complete_response()
            local hook_spy = spy.new(function() end)
            Config.hooks = Config.hooks or {}
            Config.hooks.on_response_complete = function(data)
                hook_spy(data)
            end

            assert.is_not_nil(send_prompt_callback)
            --- @diagnostic disable-next-line: need-check-nil
            send_prompt_callback(nil, nil)
            flush_schedule()

            assert.spy(hook_spy).was.called(1)
            return hook_spy.calls[1][1]
        end

        it("reports where the widget is at submit time", function()
            local hook_spy = spy.new(function() end)
            Config.hooks = Config.hooks or {}
            Config.hooks.on_prompt_submit = function(data)
                hook_spy(data)
            end

            local session = make_session()
            session:_handle_input_submit("hello")
            flush_schedule()

            assert.spy(hook_spy).was.called(1)
            assert.equal(7, hook_spy.calls[1][1].session_key)
            assert.equal(11, hook_spy.calls[1][1].tab_page_id)
        end)

        -- The completion payload is built inside a `vim.schedule`, so a tabpage
        -- captured at submit time reports a window the user may have hidden
        -- minutes ago.
        it("reports a nil tab when the widget was hidden meanwhile", function()
            local session = make_session()
            session:_handle_input_submit("hello")

            widget_tab = nil

            assert.is_nil(complete_response().tab_page_id)
        end)

        it("reports the tab the widget moved to before completing", function()
            local session = make_session()
            session:_handle_input_submit("hello")

            widget_tab = 22

            local data = complete_response()
            assert.equal(22, data.tab_page_id)
            assert.equal(7, data.session_key)
        end)

        it("drops queued response completion after destroy", function()
            local finish_spy = spy.new(function() end)
            local stop_spy = spy.new(function() end)
            local hook_spy = spy.new(function() end)
            Config.hooks = Config.hooks or {}
            Config.hooks.on_response_complete = function(data)
                hook_spy(data)
            end

            local session = make_session()
            session.message_writer.write_finish_message = finish_spy
            session.status_animation.stop = stop_spy
            session:_handle_input_submit("hello")

            assert.is_not_nil(send_prompt_callback)
            --- @diagnostic disable-next-line: need-check-nil
            send_prompt_callback(nil, nil)
            session:destroy()
            flush_schedule()

            assert.spy(finish_spy).was.called(0)
            assert.spy(stop_spy).was.called(1)
            assert.spy(hook_spy).was.called(0)
            assert.is_false(session.is_generating)
        end)

        it("titles the session from the first prompt only", function()
            local session = make_session()

            session:_handle_input_submit("add a retry to the http client")
            session:_handle_input_submit("now write the tests")

            assert.equal(
                "add a retry to the http client",
                session.chat_history.title
            )
        end)

        describe("first-turn environment context", function()
            local EnvironmentInfo = require("agentic.utils.environment_info")
            local environment = "<environment_info>fixture</environment_info>"
            local environment_stub

            before_each(function()
                environment_stub = spy.stub(EnvironmentInfo, "get_system_info")
                environment_stub:returns(environment)
            end)

            after_each(function()
                environment_stub:revert()
            end)

            for _, case in ipairs({
                {
                    name = "embeds context when supported",
                    capabilities = {
                        promptCapabilities = { embeddedContext = true },
                    },
                    content = {
                        type = "resource",
                        resource = {
                            uri = "agentic://environment",
                            mimeType = "text/plain",
                            text = environment,
                        },
                    },
                },
                {
                    name = "keeps text when unsupported",
                    capabilities = {
                        promptCapabilities = { embeddedContext = false },
                    },
                    content = { type = "text", text = environment },
                },
                {
                    name = "keeps text when embeddedContext is absent",
                    capabilities = { promptCapabilities = {} },
                    content = { type = "text", text = environment },
                },
                {
                    name = "keeps text when promptCapabilities is absent",
                    capabilities = {},
                    content = { type = "text", text = environment },
                },
                {
                    name = "keeps text when agent capabilities are absent",
                    content = { type = "text", text = environment },
                },
            }) do
                it(case.name, function()
                    local session = make_session()
                    session._is_first_message = true
                    session.agent.agent_capabilities = case.capabilities --[[@as agentic.acp.AgentCapabilities|nil]]
                    local prompts = {}
                    session.agent.send_prompt = function(
                        _self,
                        _sid,
                        prompt,
                        callback
                    )
                        prompts[#prompts + 1] = prompt
                        callback(nil, nil)
                    end

                    session:_handle_input_submit("add a docstring to hello.py")
                    flush_schedule()

                    assert.same({
                        { type = "text", text = "add a docstring to hello.py" },
                        case.content,
                    }, prompts[1])
                    assert.equal(
                        "add a docstring to hello.py",
                        session.chat_history.title
                    )

                    session:_handle_input_submit("now write the tests")
                    flush_schedule()

                    assert.same(
                        { { type = "text", text = "now write the tests" } },
                        prompts[2]
                    )
                    assert.equal(
                        "add a docstring to hello.py",
                        session.chat_history.title
                    )
                    assert.spy(environment_stub).was.called(1)
                end)
            end

            describe("before_first_prompt hook", function()
                --- @type fun(data: agentic.UserConfig.BeforeFirstPromptData): string|nil
                local original
                --- @type TestStub
                local notify_stub

                before_each(function()
                    original = Config.hooks.before_first_prompt
                    notify_stub = spy.stub(Logger, "notify")
                end)

                after_each(function()
                    Config.hooks.before_first_prompt = original
                    notify_stub:revert()
                end)

                --- @param hook fun(data: agentic.UserConfig.BeforeFirstPromptData): string|nil
                --- @return agentic.acp.Content[][]
                local function first_prompts(hook)
                    Config.hooks.before_first_prompt = hook
                    local session = make_session()
                    session._is_first_message = true
                    session.agent.agent_capabilities = {
                        promptCapabilities = { embeddedContext = false },
                    }
                    local prompts = {}
                    session.agent.send_prompt = function(
                        _self,
                        _sid,
                        prompt,
                        callback
                    )
                        prompts[#prompts + 1] = prompt
                        callback(nil, nil)
                    end

                    session:_handle_input_submit("hello")
                    session:_handle_input_submit("second")
                    flush_schedule()
                    return prompts
                end

                it(
                    "appends the return value after the environment info",
                    function()
                        local prompts = first_prompts(function()
                            return "You are running in Neovim."
                        end)

                        assert.equal(
                            environment .. "\n\nYou are running in Neovim.",
                            prompts[1][2].text
                        )
                        assert.same(
                            { { type = "text", text = "second" } },
                            prompts[2]
                        )
                    end
                )

                it(
                    "passes the session identity and provider to the hook",
                    function()
                        local hook_spy = spy.new(function()
                            return "extra"
                        end)

                        first_prompts(function(data)
                            return hook_spy(data)
                        end)

                        assert.spy(hook_spy).was.called(1)
                        local data = hook_spy.calls[1][1]
                        assert.equal("session-1", data.session_id)
                        assert.equal(7, data.session_key)
                        assert.equal("TestProvider", data.provider_name)
                        assert.is_nil(data.tab_page_id)
                    end
                )

                it("appends nothing when the hook returns nil", function()
                    local prompts = first_prompts(function()
                        return nil
                    end)

                    assert.equal(environment, prompts[1][2].text)
                end)

                it(
                    "appends nothing when the hook returns an empty string",
                    function()
                        local prompts = first_prompts(function()
                            return ""
                        end)

                        assert.equal(environment, prompts[1][2].text)
                    end
                )

                it("keeps the prompt when the hook throws", function()
                    local prompts = first_prompts(function()
                        error("boom")
                    end)

                    assert.equal(environment, prompts[1][2].text)
                    assert.spy(notify_stub).was.called(1)
                end)

                it(
                    "keeps the prompt when the hook returns a non-string",
                    function()
                        local returns_table = function()
                            return {} --[[@as any]]
                        end

                        local prompts = first_prompts(returns_table)

                        assert.equal(environment, prompts[1][2].text)
                        assert.spy(notify_stub).was.called(1)
                        assert.equal(
                            vim.log.levels.WARN,
                            notify_stub.calls[1][2]
                        )
                    end
                )

                it(
                    "stops the submission when the hook destroys the session",
                    function()
                        local session = make_session()
                        session._is_first_message = true
                        session.agent.agent_capabilities = {
                            promptCapabilities = { embeddedContext = false },
                        }
                        local prompts = {}
                        session.agent.send_prompt = function(
                            _self,
                            _sid,
                            prompt,
                            callback
                        )
                            prompts[#prompts + 1] = prompt
                            callback(nil, nil)
                        end
                        Config.hooks.before_first_prompt = function()
                            session:destroy()
                            return "extra"
                        end

                        local submitted = session:_handle_input_submit("hello")

                        assert.is_false(submitted)
                        assert.equal(0, #prompts)
                        assert.spy(notify_stub).was.called(1)
                        assert.equal(
                            vim.log.levels.WARN,
                            notify_stub.calls[1][2]
                        )
                    end
                )
            end)
        end)

        it("truncates a long first prompt to 60 characters", function()
            local session = make_session()

            session:_handle_input_submit(("x"):rep(120))

            local title = session.chat_history.title
            assert.equal(60, vim.fn.strchars(title))
            assert.equal(("x"):rep(59) .. "…", title)
        end)

        -- ASCII alone cannot tell `strcharpart` from `sub`: only multi-byte makes
        -- a byte cut land mid-sequence and produce a broken title.
        it("truncates a multi-byte prompt on a character boundary", function()
            local session = make_session()

            session:_handle_input_submit(("日"):rep(120))

            local title = session.chat_history.title
            assert.equal(60, vim.fn.strchars(title))
            assert.equal(("日"):rep(59) .. "…", title)
        end)

        -- A restored session carries the provider's own title; deriving one from
        -- the first prompt would relabel it in the picker on resume.
        it("keeps a restored title on the first submit", function()
            local session = make_session()
            session.chat_history.title = "Provider side title"
            session.history_to_send = {}

            session:_handle_input_submit("now write the tests")

            assert.equal("Provider side title", session.chat_history.title)
        end)

        it("collapses whitespace in the derived title", function()
            local session = make_session()

            session:_handle_input_submit("  fix  the\n  parser  ")

            assert.equal("fix the parser", session.chat_history.title)
        end)

        it("keeps a title at exactly 60 codepoints", function()
            local session = make_session()
            local prompt = ("x"):rep(60)

            session:_handle_input_submit(prompt)

            assert.equal(prompt, session.chat_history.title)
        end)

        it("keeps a restored title while consuming history", function()
            local session = make_session()
            --- @type agentic.acp.Content[]|nil
            local submitted_prompt
            session.chat_history.title = "restored title"
            session.history_to_send = {
                {
                    type = "user",
                    text = "old msg",
                    timestamp = os.time(),
                    provider_name = "P",
                },
            }
            session.agent.send_prompt = function(
                _self,
                _session_id,
                prompt,
                callback
            )
                submitted_prompt = prompt
                callback(nil, nil)
            end

            session:_handle_input_submit("new question")

            assert.equal("restored title", session.chat_history.title)
            assert.is_nil(session.history_to_send)
            assert.is_not_nil(submitted_prompt)
            --- @type agentic.acp.Content[]
            local prompt = submitted_prompt or {}
            assert.equal("User: old msg", prompt[1].text)
            assert.equal("new question", prompt[2].text)
        end)

        it(
            "derives a normalized title for restored history without one",
            function()
                local session = make_session()
                --- @type agentic.acp.Content[]|nil
                local submitted_prompt
                session.history_to_send = {
                    {
                        type = "user",
                        text = "old msg",
                        timestamp = os.time(),
                        provider_name = "P",
                    },
                }
                session.agent.send_prompt = function(
                    _self,
                    _session_id,
                    prompt,
                    callback
                )
                    submitted_prompt = prompt
                    callback(nil, nil)
                end

                session:_handle_input_submit("  new   question  ")

                assert.equal("new question", session.chat_history.title)
                assert.is_nil(session.history_to_send)
                assert.is_not_nil(submitted_prompt)
                --- @type agentic.acp.Content[]
                local prompt = submitted_prompt or {}
                assert.equal("User: old msg", prompt[1].text)
                assert.equal("  new   question  ", prompt[2].text)
            end
        )
    end)
end)

describe("agentic.SessionManager one-shot lifecycle", function()
    local Config = require("agentic.config")
    local AgentInstance = require("agentic.acp.agent_instance")
    local SessionRegistry = require("agentic.session_registry")
    local get_instance_stub
    local notify_stub
    local managers

    local function new_agent()
        local agent = {
            state = "ready",
            provider_config = { name = "Test Provider" },
            agent_info = { version = "1" },
            create_calls = 0,
            load_calls = 0,
            cancelled = {},
            create_error = nil,
            load_error = nil,
        }

        function agent:when_ready(on_ready, on_failure)
            self.ready_callback = on_ready
            self.failure_callback = on_failure
        end

        function agent:create_session(_handlers, callback)
            self.create_calls = self.create_calls + 1
            if self.create_error then
                callback(nil, self.create_error)
            else
                callback(self.new_response or { sessionId = "new-id" }, nil)
            end
        end

        function agent:load_session(_id, _cwd, _servers, _handlers, callback)
            self.load_calls = self.load_calls + 1
            if self.load_error then
                callback(nil, self.load_error)
            else
                callback(self.load_response or {}, nil)
            end
        end

        function agent:cancel_session(session_id)
            self.cancelled[#self.cancelled + 1] = session_id
        end

        return agent
    end

    local function make_manager(agent, on_new_session, on_resume_session)
        get_instance_stub:returns(agent)
        local manager = SessionManager:new(
            agent,
            "claude-acp",
            on_new_session or function() end,
            on_resume_session or function() end
        )
        managers[#managers + 1] = manager
        return manager
    end

    local function flush_until(predicate)
        vim.wait(100, predicate, 1)
    end

    before_each(function()
        managers = {}
        get_instance_stub = spy.stub(AgentInstance, "get_instance")
        notify_stub = spy.stub(Logger, "notify")
    end)

    after_each(function()
        for _, manager in ipairs(managers) do
            manager:destroy()
        end
        Config.hooks.on_create_session_response = nil
        notify_stub:revert()
        get_instance_stub:revert()
    end)

    it("constructs inertly from the injected client", function()
        local agent = new_agent()
        local manager = make_manager(agent)

        assert.equal(agent, manager.agent)
        assert.spy(get_instance_stub).was.called(0)
        assert.equal(0, agent.create_calls)
        assert.equal(0, agent.load_calls)
        assert.is_nil(manager.session_id)
    end)

    for _, case in ipairs({
        { kind = "new", session_id = "new-id" },
        { kind = "load", session_id = "load-id" },
    }) do
        it("starts one " .. case.kind .. " conversation", function()
            local agent = new_agent()
            local manager = make_manager(agent)
            local callback_manager
            local callback_err

            start_test_manager(manager, {
                kind = case.kind,
                session_id = case.kind == "load" and case.session_id or nil,
            }, function(value, err)
                callback_manager = value
                callback_err = err
            end)

            assert.equal(0, agent.create_calls)
            assert.equal(0, agent.load_calls)
            assert.is_not_nil(agent.ready_callback)
            agent.ready_callback(agent)
            flush_until(function()
                return callback_manager ~= nil or callback_err ~= nil
            end)

            assert.equal(manager, callback_manager)
            assert.is_nil(callback_err)
            assert.equal(case.session_id, manager.session_id)
            assert.equal(case.kind == "new" and 1 or 0, agent.create_calls)
            assert.equal(case.kind == "load" and 1 or 0, agent.load_calls)
        end)
    end

    it("prefers config options over legacy load metadata", function()
        local agent = new_agent()
        agent.load_response = {
            configOptions = {},
            modes = { currentModeId = "legacy-mode", availableModes = {} },
            models = {
                currentModelId = "legacy-model",
                availableModels = {},
            },
        }
        local manager = make_manager(agent)
        local options_stub = spy.stub(manager.config_options, "set_options")
        local modes_stub = spy.stub(manager.config_options, "set_legacy_modes")
        local models_stub =
            spy.stub(manager.config_options, "set_legacy_models")

        start_test_manager(manager, { kind = "load", session_id = "load-id" })
        assert.is_not_nil(agent.ready_callback)
        agent.ready_callback(agent)
        flush_until(function()
            return manager.session_id ~= nil
        end)

        assert.spy(options_stub).was.called(1)
        assert.spy(modes_stub).was.called(0)
        assert.spy(models_stub).was.called(0)
        options_stub:revert()
        modes_stub:revert()
        models_stub:revert()
    end)

    it("uses independent legacy mode and model load metadata", function()
        local agent = new_agent()
        agent.load_response = {
            modes = { currentModeId = "legacy-mode", availableModes = {} },
            models = {
                currentModelId = "legacy-model",
                availableModels = {},
            },
        }
        local manager = make_manager(agent)
        local modes_stub = spy.stub(manager.config_options, "set_legacy_modes")
        local models_stub =
            spy.stub(manager.config_options, "set_legacy_models")

        start_test_manager(manager, { kind = "load", session_id = "load-id" })
        assert.is_not_nil(agent.ready_callback)
        agent.ready_callback(agent)
        flush_until(function()
            return manager.session_id ~= nil
        end)

        assert.spy(modes_stub).was.called(1)
        assert.spy(models_stub).was.called(1)
        modes_stub:revert()
        models_stub:revert()
    end)

    it(
        "keeps empty load metadata empty and skips new-session defaults",
        function()
            local agent = new_agent()
            agent.load_response = {}
            local manager = make_manager(agent)
            local options_stub = spy.stub(manager.config_options, "set_options")
            local modes_stub =
                spy.stub(manager.config_options, "set_legacy_modes")
            local models_stub =
                spy.stub(manager.config_options, "set_legacy_models")
            local model_default_stub =
                spy.stub(manager.config_options, "set_initial_model")
            local mode_default_stub =
                spy.stub(manager.config_options, "set_initial_mode")
            local thought_default_stub =
                spy.stub(manager.config_options, "set_initial_thought_level")

            start_test_manager(manager, {
                kind = "load",
                session_id = "load-id",
            })
            agent.ready_callback(agent)
            flush_until(function()
                return manager.session_id ~= nil
            end)

            assert.spy(options_stub).was.called(0)
            assert.spy(modes_stub).was.called(0)
            assert.spy(models_stub).was.called(0)
            assert.spy(model_default_stub).was.called(0)
            assert.spy(mode_default_stub).was.called(0)
            assert.spy(thought_default_stub).was.called(0)
            options_stub:revert()
            modes_stub:revert()
            models_stub:revert()
            model_default_stub:revert()
            mode_default_stub:revert()
            thought_default_stub:revert()
        end
    )

    it("reports a load request failure before rollback", function()
        local agent = new_agent()
        agent.load_error = { code = -32000, message = "load failed" }
        local manager = make_manager(agent)

        start_test_manager(manager, { kind = "load", session_id = "load-id" })
        agent.ready_callback(agent)
        flush_until(function()
            return notify_stub.call_count > 0
        end)

        assert.spy(notify_stub).was.called(1)
        assert.equal(
            "Failed to load session: load failed",
            notify_stub.calls[1][1]
        )
    end)

    it("rejects a second start without dropping the adopted session", function()
        local agent = new_agent()
        local manager = make_manager(agent)
        local second_err

        start_test_manager(manager, { kind = "new" })
        agent.ready_callback(agent)
        flush_until(function()
            return manager.session_id ~= nil
        end)
        local handlers
        handlers, second_err = manager:prepare_start(
            { kind = "new" },
            function()
                return false
            end
        )

        assert.equal("new-id", manager.session_id)
        assert.equal(1, agent.create_calls)
        assert.is_nil(handlers)
        assert.is_not_nil(second_err)
    end)

    it("fires the create response hook when a new session fails", function()
        local agent = new_agent()
        agent.create_error = { code = -32000, message = "create failed" }
        local manager = make_manager(agent)
        local hook_spy = spy.new(function() end)
        Config.hooks.on_create_session_response = function(data)
            hook_spy(data)
        end

        start_test_manager(manager, { kind = "new" })
        agent.ready_callback(agent)
        flush_until(function()
            return hook_spy.call_count > 0
        end)

        assert.spy(hook_spy).was.called(1)
        local data = hook_spy.calls[1][1]
        assert.is_nil(data.response)
        assert.equal("create failed", data.err.message)
    end)

    it("builds the create hook payload outside a fast event", function()
        local Child = require("tests.helpers.child")
        local child = Child:new()
        child.setup()

        child.lua([[
            local Config = require("agentic.config")
            local SessionManager = require("agentic.session_manager")
            local SessionStarter = require("agentic.session_starter")
            _G.t = {}

            local agent = {
                provider_config = { name = "Test" },
            }
            function agent:when_ready(on_ready)
                on_ready(self)
            end
            function agent:create_session(_handlers, callback)
                local timer = vim.uv.new_timer()
                timer:start(0, 0, function()
                    timer:close()
                    _G.t.dispatch_fast = vim.in_fast_event()
                    _G.t.ok, _G.t.err = pcall(callback, nil, {
                        code = -32000,
                        message = "boom",
                    })
                end)
            end
            function agent:cancel_session() end

            local session = {
                _destroyed = false,
                _start_prepared = false,
                _session_creation_failed = false,
                _session_ready_callbacks = {},
                session_key = 3,
                session_id = nil,
                agent = agent,
                status_animation = {
                    start = function() end,
                    stop = function()
                        _G.t.stop_fast = vim.in_fast_event()
                    end,
                },
                widget = {
                    get_visible_tab_id = function()
                        _G.t.widget_fast = vim.in_fast_event()
                        vim.api.nvim_win_is_valid(1000)
                    end,
                },
                _build_handlers = function()
                    return {}
                end,
                prepare_start = SessionManager.prepare_start,
                complete_start = SessionManager.complete_start,
            }
            Config.hooks.on_create_session_response = function(data)
                _G.t.hook_data = data
            end

            local spec = { kind = "new" }
            SessionStarter.start(
                agent,
                spec,
                function(is_replaying)
                    return session:prepare_start(spec, is_replaying)
                end,
                function(result, err)
                    session:complete_start(spec, result, err)
                end
            )
            vim.wait(2000, function()
                return _G.t.widget_fast ~= nil
            end)
        ]])

        local dispatch_fast = child.lua_get("_G.t.dispatch_fast")
        local callback_ok = child.lua_get("_G.t.ok")
        local stop_fast = child.lua_get("_G.t.stop_fast")
        local widget_fast = child.lua_get("_G.t.widget_fast")
        child.stop()

        assert.is_true(dispatch_fast)
        assert.is_true(callback_ok)
        assert.is_false(stop_fast)
        assert.is_false(widget_fast)
    end)

    it("delegates slash-new without depending on the registry", function()
        local agent = new_agent()
        local on_new_session = spy.new(function() end)
        local manager = make_manager(agent, on_new_session)
        local replace_stub = spy.stub(SessionRegistry, "replace")

        assert.is_true(manager:_handle_input_submit("/new"))

        assert.spy(on_new_session).was.called_with(manager)
        assert.spy(replace_stub).was.called(0)
        replace_stub:revert()
    end)

    it("delegates slash-resume without an id to ask for one", function()
        local on_resume_session = spy.new(function() end)
        local manager = make_manager(new_agent(), nil, on_resume_session)

        assert.is_true(manager:_handle_input_submit("/resume"))

        assert.spy(on_resume_session).was.called_with(manager, nil)
    end)

    it("delegates slash-resume with the id that follows it", function()
        local on_resume_session = spy.new(function() end)
        local manager = make_manager(new_agent(), nil, on_resume_session)

        assert.is_true(manager:_handle_input_submit("/resume  abc-123 "))

        assert.spy(on_resume_session).was.called_with(manager, "abc-123")
    end)

    it("delegates slash-resume while a reply is generating", function()
        local on_resume_session = spy.new(function() end)
        local manager = make_manager(new_agent(), nil, on_resume_session)
        manager.is_generating = true

        assert.is_true(manager:_handle_input_submit("/resume"))

        assert.spy(on_resume_session).was.called(1)
    end)

    it("does not take a longer command for slash-resume", function()
        local on_resume_session = spy.new(function() end)
        local manager = make_manager(new_agent(), nil, on_resume_session)
        manager.is_generating = true

        manager:_handle_input_submit("/resumes")

        assert.spy(on_resume_session).was.called(0)
    end)

    it("does not own startup orchestration", function()
        local agent = new_agent()
        local manager = make_manager(agent)

        assert.is_nil(rawget(manager, "_starter"))
        assert.is_nil(rawget(SessionManager, "start"))
    end)

    it("cancels adopted ownership once before destroying UI", function()
        local agent = new_agent()
        local manager = make_manager(agent)
        manager.session_id = "owned-id"
        local widget_destroy_stub = spy.stub(manager.widget, "destroy")

        manager:destroy()
        manager:destroy()

        assert.same({ "owned-id" }, agent.cancelled)
        assert.spy(widget_destroy_stub).was.called(1)
        widget_destroy_stub:revert()
    end)

    it("tears down owners without owning pending startup", function()
        local agent = new_agent()
        local manager = make_manager(agent)
        local attempt = start_test_manager(manager, { kind = "new" })
        local attempt_cancel_stub = spy.stub(attempt, "cancel")
        local status_stop_stub = spy.on(manager.status_animation, "stop")
        local permission_clear_stub =
            spy.on(manager.permission_manager, "clear")
        local file_clear_stub = spy.on(manager.file_list, "clear")
        local selection_clear_stub = spy.on(manager.code_selection, "clear")
        local diagnostics_clear_stub = spy.on(manager.diagnostics_list, "clear")
        local todo_clear_stub = spy.on(manager.todo_list, "clear")
        local options_clear_stub = spy.on(manager.config_options, "clear")
        local state_clear_stub = spy.on(manager.session_state, "clear")
        local widget_destroy_stub = spy.on(manager.widget, "destroy")
        local writer_destroy_stub = spy.on(manager.message_writer, "destroy")
        manager.chat_history.session_id = "pending-id"
        manager.chat_history.title = "pending title"
        manager.chat_history.timestamp = 123
        manager.chat_history.messages = { { type = "agent", text = "old" } }
        manager.history_to_send = {}
        manager._session_ready_callbacks = { function() end }
        manager.pending_replacement_sources = { [{}] = true }
        manager.file_list._files = { "old" }
        manager.code_selection._selections = { { lines = { "old" } } }
        manager.diagnostics_list._diagnostics = { { message = "old" } }
        manager.todo_list.total_count = 1
        manager.config_options.options = { { id = "old" } }
        manager.session_state._usage = { used = 1, size = 2 }
        manager.message_writer.tool_call_blocks = { old = {} }
        manager.message_writer._last_sender = "agent"
        manager.message_writer._last_message_type = "agent_message_chunk"
        manager.message_writer._provider_name = "old-provider"
        manager.message_writer._is_restoring = true
        manager.message_writer._thinking_extmark_id = 1

        manager:destroy()
        manager:destroy()

        assert.spy(attempt_cancel_stub).was.called(0)
        assert.spy(status_stop_stub).was.called(1)
        assert.spy(permission_clear_stub).was.called(1)
        assert.spy(file_clear_stub).was.called(1)
        assert.spy(selection_clear_stub).was.called(1)
        assert.spy(diagnostics_clear_stub).was.called(1)
        assert.spy(todo_clear_stub).was.called(1)
        assert.spy(options_clear_stub).was.called(1)
        assert.spy(state_clear_stub).was.called(1)
        assert.spy(widget_destroy_stub).was.called(1)
        assert.spy(writer_destroy_stub).was.called(1)
        assert.is_nil(manager.chat_history.session_id)
        assert.equal("", manager.chat_history.title)
        assert.equal(0, manager.chat_history.timestamp)
        assert.equal(0, #manager.chat_history.messages)
        assert.is_nil(manager.history_to_send)
        assert.equal(0, #manager._session_ready_callbacks)
        assert.is_nil(manager.pending_replacement_sources)
        assert.is_true(manager.file_list:is_empty())
        assert.is_true(manager.code_selection:is_empty())
        assert.is_true(manager.diagnostics_list:is_empty())
        assert.is_true(manager.todo_list:is_empty())
        assert.equal(0, #manager.config_options.options)
        assert.is_nil(manager.session_state:get_context_used())
        assert.same({}, manager.message_writer.tool_call_blocks)
        assert.is_nil(manager.message_writer._last_sender)
        assert.is_nil(manager.message_writer._last_message_type)
        assert.is_nil(manager.message_writer._provider_name)
        assert.is_false(manager.message_writer._is_restoring)
        assert.is_nil(manager.message_writer._thinking_extmark_id)
        attempt_cancel_stub:revert()
        status_stop_stub:revert()
        permission_clear_stub:revert()
        file_clear_stub:revert()
        selection_clear_stub:revert()
        diagnostics_clear_stub:revert()
        todo_clear_stub:revert()
        options_clear_stub:revert()
        state_clear_stub:revert()
        widget_destroy_stub:revert()
        writer_destroy_stub:revert()
    end)
end)

describe("agentic.SessionManager sub-agent activity", function()
    local ACPClient = require("agentic.acp.acp_client")
    local Config = require("agentic.config")
    local MessageWriter = require("agentic.ui.message_writer")

    local PARENT_ID = "toolu_01Agent"
    local SUMMARY_HEADER =
        " think(Explore the repo) · sub-agent: 2 tool calls, last: execute(git log) "

    --- @type TestStub
    local get_instance_stub
    --- @type TestStub
    local notify_stub
    --- @type TestStub
    local schedule_stub
    --- @type TestStub
    local health_check_stub
    --- @type TestStub
    local checktime_stub
    --- @type agentic.UserConfig.ToolCalls.SubagentActivity
    local original_activity
    --- @type agentic.SessionManager
    local session
    --- @type integer[]
    local extra_buffers

    before_each(function()
        local AgentInstance = require("agentic.acp.agent_instance")
        local ACPHealth = require("agentic.acp.acp_health")

        original_activity = Config.tool_calls.subagent_activity
        extra_buffers = {}
        notify_stub = spy.stub(Logger, "notify")
        checktime_stub = spy.stub(vim.cmd, "checktime")
        schedule_stub = spy.stub(vim, "schedule")
        schedule_stub:invokes(function(fn)
            fn()
        end)
        health_check_stub = spy.stub(ACPHealth, "check_configured_provider")
        health_check_stub:returns(true)
        get_instance_stub = spy.stub(AgentInstance, "get_instance")
        get_instance_stub:invokes(function(provider_name)
            --- @type agentic.acp.ACPClient
            local fake = {}
            fake.provider_config = { name = provider_name or "Test" }
            fake.agent_info = {}
            function fake:cancel_session() end
            return fake
        end)

        session = new_test_manager()
        session.session_id = "test-session" --[[@as string]]
    end)

    after_each(function()
        session:destroy()
        for _, bufnr in ipairs(extra_buffers) do
            vim.api.nvim_buf_delete(bufnr, { force = true })
        end
        Config.tool_calls.subagent_activity = original_activity
        notify_stub:revert()
        checktime_stub:revert()
        schedule_stub:revert()
        health_check_stub:revert()
        get_instance_stub:revert()
    end)

    --- @param tool_name string
    local function subagent_meta(tool_name)
        return {
            claudeCode = { toolName = tool_name, parentToolUseId = PARENT_ID },
        }
    end

    local AGENT_CALL = {
        sessionUpdate = "tool_call",
        toolCallId = PARENT_ID,
        title = "Explore the repo",
        kind = "think",
        status = "pending",
        rawInput = {
            description = "Explore the repo",
            prompt = "Find the session manager",
            subagent_type = "Explore",
        },
        content = {
            {
                type = "content",
                content = { type = "text", text = "Find the session manager" },
            },
        },
        _meta = { claudeCode = { toolName = "Agent" } },
    }

    --- @param id string
    --- @param command string
    local function bash_call(id, command)
        return {
            sessionUpdate = "tool_call",
            toolCallId = id,
            title = command,
            kind = "execute",
            status = "pending",
            rawInput = { command = command, description = "Run " .. command },
            _meta = subagent_meta("Bash"),
        }
    end

    --- @param id string
    --- @param tool_name string
    --- @param output string
    local function completed(id, tool_name, output)
        return {
            sessionUpdate = "tool_call_update",
            toolCallId = id,
            status = "completed",
            content = {
                {
                    type = "content",
                    content = { type = "text", text = output },
                },
            },
            _meta = subagent_meta(tool_name),
        }
    end

    local SUBAGENT_TEXT = {
        sessionUpdate = "agent_message_chunk",
        content = { type = "text", text = "Sub-agent report text" },
        _meta = subagent_meta(nil),
    }

    --- @param update table
    --- @return agentic.ui.MessageWriter.ToolCallBlock
    local function to_block(update)
        return ACPClient.__build_tool_call_message(ACPClient, update)
    end

    --- @param replaying boolean
    local function deliver_subagent_run(replaying)
        local handlers = session:_build_handlers(function()
            return replaying
        end)
        handlers.on_tool_call(to_block(AGENT_CALL))
        handlers.on_tool_call(to_block(bash_call("toolu_c1", "git status")))
        handlers.on_tool_call_update(
            to_block(completed("toolu_c1", "Bash", "On branch main"))
        )
        handlers.on_session_update(SUBAGENT_TEXT)
        handlers.on_tool_call(to_block(bash_call("toolu_c2", "git log")))
    end

    --- @param bufnr integer|nil
    --- @return string[] lines
    local function chat_lines(bufnr)
        return vim.api.nvim_buf_get_lines(
            bufnr or session.widget.buf_nrs.chat,
            0,
            -1,
            false
        )
    end

    --- @param lines string[]
    --- @param needle string
    local function has_line(lines, needle)
        return vim.tbl_contains(lines, needle)
    end

    --- @param lines string[]
    --- @param text string
    local function mentions(lines, text)
        return table.concat(lines, "\n"):find(text, 1, true) ~= nil
    end

    it("renders each sub-agent call as its own block by default", function()
        deliver_subagent_run(false)

        local lines = chat_lines()
        assert.is_true(has_line(lines, " execute(git status) "))
        assert.is_true(has_line(lines, " execute(git log) "))
        assert.is_false(mentions(lines, "· sub-agent:"))
    end)

    it("summarises sub-agent activity on the Agent call", function()
        Config.tool_calls.subagent_activity = "summary"

        deliver_subagent_run(false)

        local lines = chat_lines()
        assert.is_true(has_line(lines, SUMMARY_HEADER))
        assert.is_false(has_line(lines, " execute(git status) "))
        assert.is_false(has_line(lines, " execute(git log) "))
        assert.is_false(mentions(lines, "On branch main"))
        assert.is_false(mentions(lines, "Sub-agent report text"))
        assert.is_nil(session.message_writer.tool_call_blocks["toolu_c1"])
    end)

    it("summarises the same way while replaying a session", function()
        Config.tool_calls.subagent_activity = "summary"

        deliver_subagent_run(true)

        local lines = chat_lines()
        assert.is_true(has_line(lines, SUMMARY_HEADER))
        assert.is_false(has_line(lines, " execute(git status) "))
    end)

    it("keeps only the summary in history for a provider switch", function()
        Config.tool_calls.subagent_activity = "summary"
        deliver_subagent_run(false)

        local bufnr = vim.api.nvim_create_buf(false, true)
        extra_buffers[#extra_buffers + 1] = bufnr
        local writer = MessageWriter:new(bufnr)
        writer:replay_history_messages(
            vim.deepcopy(session.chat_history.messages)
        )

        local lines = chat_lines(bufnr)
        assert.is_true(has_line(lines, SUMMARY_HEADER))
        assert.is_false(has_line(lines, " execute(git status) "))
        assert.is_false(mentions(lines, "Sub-agent report text"))
    end)

    it("gives a sub-agent permission request a block", function()
        Config.tool_calls.subagent_activity = "summary"
        local handlers = session:_build_handlers()
        handlers.on_tool_call(to_block(AGENT_CALL))

        local request = {
            sessionId = "test-session",
            toolCall = bash_call("toolu_c3", "rm -rf build"),
            options = {
                { optionId = "allow", name = "Allow", kind = "allow_once" },
                { optionId = "reject", name = "Reject", kind = "reject_once" },
            },
        }
        -- ACPClient's order: the tool call update, then the request.
        handlers.on_tool_call_update(to_block(request.toolCall))
        handlers.on_request_permission(request, function() end)

        assert.is_true(has_line(chat_lines(), " execute(rm -rf build) "))
        assert.is_not_nil(session.message_writer:get_button_row("toolu_c3", 1))

        handlers.on_tool_call_update(
            to_block(completed("toolu_c3", "Bash", "removed"))
        )

        assert.equal(
            "completed",
            session.message_writer.tool_call_blocks["toolu_c3"].status
        )
        assert.is_false(session.permission_manager:has_pending())
        assert.is_true(
            has_line(
                chat_lines(),
                " think(Explore the repo) · sub-agent: 1 tool call, last: execute(rm -rf build) "
            )
        )
    end)

    it("keeps a sub-agent's todo list out of the todo panel", function()
        Config.tool_calls.subagent_activity = "summary"
        local render_stub = spy.stub(session.todo_list, "render")
        local entries = {
            { content = "Read files", priority = "medium", status = "pending" },
        }

        session:_on_session_update({
            sessionUpdate = "plan",
            entries = entries,
            _meta = subagent_meta("TodoWrite"),
        })
        local subagent_renders = #render_stub.calls
        session:_on_session_update({ sessionUpdate = "plan", entries = entries })
        render_stub:revert()

        assert.equal(0, subagent_renders)
        assert.equal(1, #render_stub.calls)
    end)

    it("reloads buffers when a summarised call edits a file", function()
        Config.tool_calls.subagent_activity = "summary"
        local handlers = session:_build_handlers()
        handlers.on_tool_call(to_block(AGENT_CALL))
        handlers.on_tool_call(to_block({
            sessionUpdate = "tool_call",
            toolCallId = "toolu_edit",
            title = "Edit lua/init.lua",
            kind = "edit",
            status = "pending",
            locations = { { path = "lua/init.lua" } },
            _meta = subagent_meta("Edit"),
        }))

        assert.spy(checktime_stub).was.called(0)

        handlers.on_tool_call_update(
            to_block(completed("toolu_edit", "Edit", "done"))
        )

        assert.spy(checktime_stub).was.called(1)
        assert.is_nil(session.message_writer.tool_call_blocks["toolu_edit"])
    end)
end)

describe("agentic.SessionManager sub-agent footer", function()
    local ACPClient = require("agentic.acp.acp_client")
    local Config = require("agentic.config")

    local NS_ANIMATION = vim.api.nvim_create_namespace("agentic_animation")

    --- @type TestStub
    local get_instance_stub
    --- @type TestStub
    local schedule_stub
    --- @type TestStub
    local health_check_stub
    --- @type TestStub
    local defer_stub
    --- @type agentic.UserConfig.ToolCalls.SubagentActivity
    local original_activity
    --- @type agentic.SessionManager
    local session
    --- @type fun(response: table|nil, err: table|nil)|nil
    local finish_turn
    --- @type string[] Session ids the fake agent was sent `session/cancel` for
    local cancelled

    before_each(function()
        local AgentInstance = require("agentic.acp.agent_instance")
        local ACPHealth = require("agentic.acp.acp_health")

        original_activity = Config.tool_calls.subagent_activity
        Config.tool_calls.subagent_activity = "summary"
        finish_turn = nil
        cancelled = {}
        schedule_stub = spy.stub(vim, "schedule")
        schedule_stub:invokes(function(fn)
            fn()
        end)
        -- The spinner's frames would otherwise outlive the test.
        defer_stub = spy.stub(vim, "defer_fn")
        health_check_stub = spy.stub(ACPHealth, "check_configured_provider")
        health_check_stub:returns(true)
        get_instance_stub = spy.stub(AgentInstance, "get_instance")
        get_instance_stub:invokes(function(provider_name)
            --- @type agentic.acp.ACPClient
            local fake = {}
            fake.provider_config = { name = provider_name or "Test" }
            fake.agent_info = {}
            function fake:cancel_session() end
            function fake:send_prompt(_session_id, _prompt, callback)
                finish_turn = callback
            end
            function fake:stop_generation(session_id)
                cancelled[#cancelled + 1] = session_id
            end
            return fake
        end)

        session = new_test_manager()
        session.session_id = "test-session" --[[@as string]]
        session._is_first_message = false
    end)

    after_each(function()
        session:destroy()
        Config.tool_calls.subagent_activity = original_activity
        schedule_stub:revert()
        defer_stub:revert()
        health_check_stub:revert()
        get_instance_stub:revert()
    end)

    --- @param id string
    --- @param description string
    local function agent_call(id, description)
        return {
            sessionUpdate = "tool_call",
            toolCallId = id,
            title = description,
            kind = "think",
            status = "pending",
            rawInput = { description = description, prompt = description },
            _meta = { claudeCode = { toolName = "Agent" } },
        }
    end

    --- @param parent_id string
    --- @param id string
    --- @param command string
    local function bash_call(parent_id, id, command)
        return {
            sessionUpdate = "tool_call",
            toolCallId = id,
            title = command,
            kind = "execute",
            status = "pending",
            rawInput = { command = command },
            _meta = {
                claudeCode = { toolName = "Bash", parentToolUseId = parent_id },
            },
        }
    end

    --- @param id string
    --- @param status agentic.acp.ToolCallStatus
    local function finished(id, status)
        return {
            sessionUpdate = "tool_call_update",
            toolCallId = id,
            status = status,
        }
    end

    --- @param update table
    --- @return agentic.ui.MessageWriter.ToolCallBlock
    local function to_block(update)
        return ACPClient.__build_tool_call_message(ACPClient, update)
    end

    --- @param replaying boolean
    local function start_two_subagents(replaying)
        local handlers = session:_build_handlers(function()
            return replaying
        end)
        handlers.on_tool_call(to_block(agent_call("toolu_A", "Explore")))
        handlers.on_tool_call(to_block(agent_call("toolu_B", "Review")))
        handlers.on_tool_call(to_block(bash_call("toolu_B", "toolu_b1", "ls")))
        handlers.on_tool_call(to_block(bash_call("toolu_A", "toolu_a1", "pwd")))
        handlers.on_tool_call(
            to_block(bash_call("toolu_A", "toolu_a2", "git status"))
        )
        return handlers
    end

    --- Text of each footer row below the spinner, and the row it hangs off.
    --- @return string[] footer
    --- @return integer|nil row
    local function footer()
        local marks = vim.api.nvim_buf_get_extmarks(
            session.widget.buf_nrs.chat,
            NS_ANIMATION,
            0,
            -1,
            { details = true }
        )
        local texts = {}
        local mark = marks[1]
        for _, line in ipairs(mark and mark[4].virt_lines or {}) do
            local text = line[#line][1]
            if text:find("sub-agent:", 1, true) then
                texts[#texts + 1] = text
            end
        end
        return texts, mark and mark[2]
    end

    local EXPLORE_HEADER =
        " think(Explore) · sub-agent: 2 tool calls, last: execute(git status) "
    local REVIEW_HEADER =
        " think(Review) · sub-agent: 1 tool call, last: execute(ls) "

    it("pins each running sub-agent to the end of the chat", function()
        session.is_generating = true

        start_two_subagents(false)

        local texts, row = footer()
        assert.equal({ EXPLORE_HEADER, REVIEW_HEADER }, texts)
        local chat = session.widget.buf_nrs.chat
        assert.equal(vim.api.nvim_buf_line_count(chat) - 1, row)
    end)

    it("drops a sub-agent once its Agent call completes or fails", function()
        session.is_generating = true
        local handlers = start_two_subagents(false)

        handlers.on_tool_call_update(to_block(finished("toolu_A", "completed")))
        local after_complete = footer()
        handlers.on_tool_call_update(to_block(finished("toolu_B", "failed")))

        assert.equal({ REVIEW_HEADER }, after_complete)
        assert.equal({}, (footer()))
        local lines = vim.api.nvim_buf_get_lines(
            session.widget.buf_nrs.chat,
            0,
            -1,
            false
        )
        assert.is_true(vim.tbl_contains(lines, EXPLORE_HEADER))
    end)

    it("clears the footer when the turn ends", function()
        assert.is_true(session:_handle_input_submit("Explore and review"))
        start_two_subagents(false)
        assert.equal(2, #footer())
        assert.is_not_nil(finish_turn)
        ---@cast finish_turn fun(response: table|nil, err: table|nil)

        finish_turn({ stopReason = "cancelled" }, nil)

        assert.equal({}, (footer()))
    end)

    it("pins nothing while replaying a session", function()
        start_two_subagents(true)

        assert.equal({}, (footer()))
    end)

    it("pins nothing when sub-agent activity is shown in full", function()
        Config.tool_calls.subagent_activity = "full"
        session.is_generating = true

        start_two_subagents(false)

        assert.equal({}, (footer()))
    end)

    -- Subagent sessions, ACP RFD: https://agentclientprotocol.com/rfds/subagents
    describe("with subagent sessions", function()
        local CHILD_HEADER =
            " SubAgent(Run sleep and cat notes) · sub-agent: 1 tool call, last: execute(sleep 20; cat notes.txt) "

        --- @param replaying boolean
        --- @return agentic.acp.ClientHandlers handlers
        local function handlers_for(replaying)
            return session:_build_handlers(function()
                return replaying
            end)
        end

        --- @param handlers agentic.acp.ClientHandlers
        --- @param state agentic.acp.SubagentWorkState|nil
        --- @param capabilities agentic.acp.SubagentCapabilities|nil
        local function associate(handlers, state, capabilities)
            handlers.on_subagent_update({
                child_session_id = "c1",
                parent_session_id = "test-session",
                title = "Run sleep and cat notes",
                agent_type = "general-purpose",
                capabilities = capabilities,
                state = state,
            })
        end

        --- @param handlers agentic.acp.ClientHandlers
        local function child_runs_bash(handlers)
            local block = to_block(
                bash_call("toolu_launch", "toolu_c1", "sleep 20; cat notes.txt")
            )
            block.parent_tool_call_id = nil
            block.subagent_session_id = "c1"
            handlers.on_tool_call(block)
        end

        --- @return string|nil hl_group
        local function child_border_hl_group()
            local block = session.message_writer.tool_call_blocks.c1
            local pos = vim.api.nvim_buf_get_extmark_by_id(
                session.widget.buf_nrs.chat,
                ToolCallBlocks.NS_TOOL_BLOCKS,
                block.extmark_id,
                {}
            )
            local _, hl_group = ToolBlockBorder.glyph_for_line(
                session.widget.buf_nrs.chat,
                pos[1],
                0
            )
            return hl_group
        end

        it("draws a sub-agent's border in its agent type's colour", function()
            local handlers = handlers_for(false)

            associate(handlers, { kind = "running" })
            local written = child_border_hl_group()
            associate(handlers, { kind = "idle", stop_reason = "end_turn" })

            local expected = Theme.get_subagent_hl_group("general-purpose")
            assert.equal(expected, written)
            assert.equal(expected, child_border_hl_group())
        end)

        it(
            "leaves the line numbers in a sub-agent's block uncoloured",
            function()
                associate(handlers_for(false), { kind = "running" })

                local block = session.message_writer.tool_call_blocks.c1
                local pos = vim.api.nvim_buf_get_extmark_by_id(
                    session.widget.buf_nrs.chat,
                    ToolCallBlocks.NS_TOOL_BLOCKS,
                    block.extmark_id,
                    { details = true }
                )
                assert.equal(
                    Theme.get_subagent_hl_group("general-purpose"),
                    child_border_hl_group()
                )
                assert.is_nil(pos[3].number_hl_group)
            end
        )

        it("draws a sub-agent without a type in the fence colour", function()
            handlers_for(false).on_subagent_update({
                child_session_id = "c1",
                parent_session_id = "test-session",
                title = "Run sleep and cat notes",
            })

            assert.equal(
                Theme.HL_GROUPS.CODE_BLOCK_FENCE,
                child_border_hl_group()
            )
        end)

        describe("with subagent_color configured", function()
            local logger_stub

            before_each(function()
                logger_stub = spy.stub(Logger, "notify")
            end)

            after_each(function()
                logger_stub:revert()
                Config.subagent_color = nil
            end)

            local HASHED = Theme.get_subagent_hl_group("general-purpose")

            --- @type { name: string, subagent_color: function, expected: string }[]
            local CASES = {
                {
                    name = "uses the colour it names for the agent type",
                    subagent_color = function(agent_type)
                        return agent_type == "general-purpose" and "pink" or nil
                    end,
                    expected = Theme.HL_GROUPS.SUBAGENT_PINK,
                },
                {
                    name = "falls back to the hash when it returns nil",
                    subagent_color = function()
                        return nil
                    end,
                    expected = HASHED,
                },
                {
                    name = "falls back to the hash for an unknown colour",
                    subagent_color = function()
                        return "magenta"
                    end,
                    expected = HASHED,
                },
                {
                    name = "falls back to the hash for a non-string",
                    subagent_color = function()
                        return 3
                    end,
                    expected = HASHED,
                },
                {
                    name = "falls back to the hash when it errors",
                    subagent_color = function()
                        error("no frontmatter")
                    end,
                    expected = HASHED,
                },
            }

            for _, case in ipairs(CASES) do
                it(case.name, function()
                    Config.subagent_color = case.subagent_color

                    associate(handlers_for(false), { kind = "running" })

                    assert.equal(case.expected, child_border_hl_group())
                end)
            end

            it(
                "asks once per sub-agent, so an error is reported once",
                function()
                    local calls = 0
                    Config.subagent_color = function()
                        calls = calls + 1
                        error("no frontmatter")
                    end
                    local handlers = handlers_for(false)

                    associate(handlers, { kind = "running" })
                    associate(
                        handlers,
                        { kind = "idle", stop_reason = "end_turn" }
                    )

                    assert.equal(1, calls)
                    assert.spy(logger_stub).was.called(1)
                end
            )

            it("reports an error it raises", function()
                Config.subagent_color = function()
                    error("no frontmatter")
                end

                associate(handlers_for(false), { kind = "running" })

                assert.spy(logger_stub).was.called(1)
            end)
        end)

        it("marks a pinned sub-agent with its agent type's colour", function()
            local handlers = handlers_for(false)

            associate(handlers, { kind = "running" })

            local marks = vim.api.nvim_buf_get_extmarks(
                session.widget.buf_nrs.chat,
                NS_ANIMATION,
                0,
                -1,
                { details = true }
            )
            local virt_lines = marks[1][4].virt_lines or {}
            local pinned = virt_lines[#virt_lines]
            assert.equal(
                { "▌", Theme.get_subagent_hl_group("general-purpose") },
                pinned[1]
            )
        end)

        it("pins a running sub-agent after its parent's turn ends", function()
            local handlers = handlers_for(false)
            assert.is_false(session.is_generating)

            associate(handlers, { kind = "running" })
            child_runs_bash(handlers)

            local texts, row = footer()
            assert.equal({ CHILD_HEADER }, texts)
            local chat = session.widget.buf_nrs.chat
            assert.equal(vim.api.nvim_buf_line_count(chat) - 1, row)
        end)

        it("pins a running sub-agent once during its parent's turn", function()
            local handlers = handlers_for(false)
            session.is_generating = true

            associate(handlers, { kind = "running" })
            child_runs_bash(handlers)

            assert.equal({ CHILD_HEADER }, (footer()))
        end)

        it(
            "unpins a sub-agent that goes idle, keeping it in the chat",
            function()
                local handlers = handlers_for(false)
                associate(handlers, { kind = "running" })
                child_runs_bash(handlers)

                associate(handlers, { kind = "idle", stop_reason = "end_turn" })

                assert.equal({}, (footer()))
                local lines = vim.api.nvim_buf_get_lines(
                    session.widget.buf_nrs.chat,
                    0,
                    -1,
                    false
                )
                assert.is_true(vim.tbl_contains(lines, CHILD_HEADER))
            end
        )

        it("pins a sub-agent that waits on the user", function()
            local handlers = handlers_for(false)
            associate(handlers, { kind = "running" })
            child_runs_bash(handlers)

            associate(handlers, { kind = "requires_action" })

            assert.equal({ CHILD_HEADER }, (footer()))
        end)

        it("keeps the state when an update leaves it out", function()
            local handlers = handlers_for(false)
            associate(handlers, { kind = "running" })
            child_runs_bash(handlers)

            associate(handlers, nil)

            assert.equal({ CHILD_HEADER }, (footer()))
        end)

        it("does not pin a sub-agent whose work is unknown", function()
            local handlers = handlers_for(false)
            associate(handlers, { kind = "running" })
            child_runs_bash(handlers)

            associate(handlers, { kind = "unknown" })

            assert.equal({}, (footer()))
        end)

        it("does not pin a running state replayed from history", function()
            local replayed = handlers_for(true)
            associate(replayed, { kind = "running" })
            child_runs_bash(replayed)
            local after_replay = footer()

            associate(handlers_for(false), { kind = "running" })

            assert.equal({}, after_replay)
            assert.equal({ CHILD_HEADER }, (footer()))
        end)

        describe("stop_subagents", function()
            local CANCEL = { cancel = true }

            --- Each case announces c1 with `first`, then sends the `later` updates.
            --- @type { name: string, replaying?: boolean, first: table, later?: table[], cancelled: string[] }[]
            local CASES = {
                {
                    name = "cancels a running child that grants cancel",
                    first = { { kind = "running" }, CANCEL },
                    cancelled = { "c1" },
                },
                {
                    name = "cancels a child waiting on the user",
                    first = { { kind = "running" }, CANCEL },
                    later = { { { kind = "requires_action" } } },
                    cancelled = { "c1" },
                },
                {
                    name = "leaves an idle child alone",
                    first = { { kind = "running" }, CANCEL },
                    later = { { { kind = "idle", stop_reason = "end_turn" } } },
                    cancelled = {},
                },
                {
                    name = "leaves a child whose work is unknown alone",
                    first = { { kind = "running" }, CANCEL },
                    later = { { { kind = "unknown" } } },
                    cancelled = {},
                },
                {
                    name = "never cancels a child that withholds cancel",
                    first = { { kind = "running" }, { cancel = false } },
                    cancelled = {},
                },
                {
                    name = "keeps the grant when a later update leaves it out",
                    first = {
                        { kind = "idle", stop_reason = "end_turn" },
                        CANCEL,
                    },
                    later = { { { kind = "running" } } },
                    cancelled = { "c1" },
                },
                {
                    name = "drops the grant when a later set withholds it",
                    first = { { kind = "running" }, CANCEL },
                    later = { { { kind = "running" }, { cancel = false } } },
                    cancelled = {},
                },
                {
                    name = "leaves a running state replayed from history alone",
                    replaying = true,
                    first = { { kind = "running" }, CANCEL },
                    cancelled = {},
                },
            }

            for _, case in ipairs(CASES) do
                it(case.name, function()
                    local handlers = handlers_for(case.replaying == true)
                    associate(handlers, case.first[1], case.first[2])
                    for _, update in ipairs(case.later or {}) do
                        associate(handlers, update[1], update[2])
                    end

                    session:stop_subagents()

                    assert.equal(case.cancelled, cancelled)
                end)
            end

            it("answers the stopped child's prompts and no other", function()
                local handlers = handlers_for(false)
                associate(handlers, { kind = "requires_action" }, CANCEL)
                local answers = {}
                for _, session_id in ipairs({ "test-session", "c1" }) do
                    session.permission_manager:add_request({
                        sessionId = session_id,
                        toolCall = { toolCallId = "tc-" .. session_id },
                        options = {},
                    }, function(option_id)
                        answers[session_id] = option_id or "cancelled"
                    end)
                end

                session:stop_subagents()

                assert.equal({ c1 = "cancelled" }, answers)
            end)
        end)
    end)
end)
