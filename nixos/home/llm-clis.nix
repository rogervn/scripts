# localModel: name of a preset in localModels, or null for no local model.
{
  localModel ? null,
}:
{
  lib,
  pkgs,
  osConfig,
  ...
}:
let
  localModels = {
    # For AMD GPUs with 16 GB of VRAM.
    "muse-glimmer-1.5-3bit" = {
      package = pkgs.llama-cpp-rocm;
      # 3-bit: the 4-bit file leaves too little VRAM for context.
      repo = "unsloth/Muse-Glimmer-1.5-30B-GGUF:UD-Q3_K_XL";
      id = "muse-glimmer-1.5";
      name = "Muse Glimmer 1.5 30B";
      context = 65536;
      effort = "high";
      extraArgs = [
        "-ngl"
        "999"
        # llama.cpp 1.2.0 predates Glimmer 1.5 vision support.
        "--no-mmproj"
        "--temp"
        "1.0"
        "--top-p"
        "0.95"
        "--top-k"
        "64"
      ];
    };
  };
  hasLocalModel = localModel != null;
  model =
    localModels.${localModel}
      or (throw "llm-clis: unknown localModel '${localModel}', expected one of: ${lib.concatStringsSep ", " (lib.attrNames localModels)}");
  localPort = 9931;
in
{
  home = {
    packages =
      with pkgs;
      [
        claude-code
        codex
        # TODO: drop once https://github.com/NixOS/nixpkgs/issues/607439 is fixed (test harness breakage)
        (ha-mcp.overridePythonAttrs { doCheck = false; })
        uv
        python313
      ]
      ++ lib.optional hasLocalModel model.package;

    file.".pi/agent/agents/delegate.md".text = ''
      ---
      name: delegate
      description: Generic child for an explicitly assigned task
      model: inherit
      defaultContext: fresh
      systemPromptMode: append
      inheritProjectContext: true
      inheritSkills: true
      ---

      Complete only the assigned task. Do not spawn other agents.
      Report the result and any unresolved blockers.
    '';

    file.".pi/agent/AGENTS.md".text = ''
      ## Subagent delegation

      Work on the user's task directly by default. Invoke a subagent only when
      the user explicitly asks to use a subagent, agent, or a named role. Do not
      interpret a request to research, review, investigate, or implement as a
      delegation request by itself.

      When explicitly asked, delegate only the bounded portion requested and
      retain responsibility for the task, judgment, and final answer. Use the
      generic delegate for each independently scoped task, with fresh context
      and the current model unless the user requests otherwise. Do not delegate
      further from a subagent. Isolate parallel edits or use only one writer.
    '';
  };

  # Start on demand with `systemctl --user start local-llm`; the first start downloads the model.
  systemd.user.services.local-llm = lib.mkIf hasLocalModel {
    Unit.Description = "${model.name} (llama.cpp server)";
    Service = {
      ExecStart = lib.escapeShellArgs (
        [
          (lib.getExe' model.package "llama-server")
          "-hf"
          model.repo
          "--alias"
          model.id
          "--host"
          "127.0.0.1"
          # The default lets any website query the server.
          "--cors-origins"
          "localhost"
          "--port"
          (toString localPort)
          "-c"
          (toString model.context)
          "--reasoning-effort"
          model.effort
          "--parallel"
          "1"
          # Unload after 10 idle minutes to give the VRAM back.
          "--sleep-idle-seconds"
          "600"
        ]
        ++ model.extraArgs
      );
      Restart = "on-failure";
      RestartSec = 10;
    };
  };

  programs.pi-coding-agent = {
    enable = true;
    extraPackages = [ pkgs.nodejs ];
    settings = {
      # Bare extension specs stay updateable with `pi update --extensions`.
      defaultProvider = lib.mkIf hasLocalModel "local";
      defaultModel = lib.mkIf hasLocalModel model.id;
      defaultThinkingLevel = if hasLocalModel then model.effort else "medium";
      subagents.disableBuiltins = true;
      packages = [
        "npm:@burneikis/pi-vim"
        "npm:pi-subagents"
        "npm:pi-mcp-adapter"
        "npm:pi-web-access"
        "npm:@hk_net/pi-usage-bars"
        "npm:@juicesharp/rpiv-ask-user-question"
      ];
    };
    models = lib.mkIf hasLocalModel {
      providers.local = {
        baseUrl = "http://127.0.0.1:${toString localPort}/v1";
        api = "openai-completions";
        # pi requires a key; the server ignores it.
        apiKey = "local";
        compat.supportsReasoningEffort = true;
        models = [
          {
            inherit (model) id name;
            reasoning = true;
            thinkingLevelMap = {
              off = null;
              minimal = null;
              xhigh = "xhigh";
            };
            contextWindow = model.context;
            maxTokens = 16384;
          }
        ];
      };
    };
  };

  programs.opencode = {
    enable = true;
    cli.plugins = [
      {
        package = "@leohenon/opencode-vim-plugin";
        options = {
          enabled = true;
          vim_escape_sequence = "jk";
          vim_enter_submit = true;
          vim_insert_after_submit = true;
        };
      }
    ];
    settings = {
      model = "openrouter/deepseek/deepseek-v4-pro-0813";
      small_model = "openrouter/deepseek/deepseek-v4-flash";
      agent.explore.model = "openrouter/deepseek/deepseek-v4-flash";
      agent.explore.description = "Use for ALL file and web discovery: finding files, grepping/globbing for symbols, mapping the codebase, and web search/fetch lookups. Delegate here before reading full file contents yourself.";
      provider.openrouter.options.apiKey = "{file:${osConfig.age.secrets.openrouter_api_key.path}}";
      provider.llama-cpp = lib.mkIf hasLocalModel {
        npm = "@ai-sdk/openai-compatible";
        name = "llama.cpp (local)";
        options.baseURL = "http://127.0.0.1:${toString localPort}/v1";
        models.${model.id} = {
          inherit (model) name;
          limit = {
            inherit (model) context;
            output = 16384;
          };
        };
      };
    };
  };
}
