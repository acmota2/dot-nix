{
  config,
  isHomeManager,
  lib,
  meta,
  pkgs,
  unstable,
  ...
}:
let
  llama-pkg = pkgs.llama-cpp-rocm;
  username = config.hostSettings.users.default.username;
  models-folder = "/var/lib/llama-models";
in
lib.mkMerge [
  {
    environment.systemPackages = with pkgs; [
      aider-chat
      unstable.opencode
    ];

    sops.secrets = {
      "librechat-env" = {
        format = "dotenv";
        sopsFile = ../../secrets/librechat.env;
        owner = username;
      };
      "librechat-pgvector" = {
        format = "dotenv";
        sopsFile = ../../secrets/librechat-rag-pgvector.env;
        owner = username;
      };
    };

    virtualisation.oci-containers = {
      backend = "podman";
      containers = {
        librechat-db = {
          image = "mongo:6.0";
          ports = [ "127.0.0.1:27017:27017" ];
          volumes = [ "librechat-db-data:/data/db" ];
        };

        librechat-meilisearch = {
          image = "getmeili/meilisearch:v1.5.0";
          ports = [ "127.0.0.1:7700:7700" ];
          environmentFiles = [ config.sops.secrets."librechat-env".path ];
          environment = {
            MEILI_NO_ANALYTICS = "true";
            MEILI_MASTER_KEY = "$MEILISEARCH_MASTER_KEY";
          };
          volumes = [ "librechat-meili-data:/meili_data" ];
        };

        librechat-pgvector = {
          image = "pgvector/pgvector:0.8.0-pg15";
          ports = [ "127.0.0.1:54321:5432" ];
          environmentFiles = [ config.sops.secrets."librechat-pgvector".path ];
          volumes = [ "pgdata2:/var/lib/postgresql/data" ];
        };

        librechat-rag-api = {
          image = "registry.librechat.ai/librechat-ai/librechat-rag-api-dev:latest";
          ports = [ "127.0.0.1:8000:8000" ];
          dependsOn = [ "librechat-pgvector" ];
          environmentFiles = [ config.sops.secrets."librechat-pgvector".path ];
          environment = {
            HOST = "0.0.0.0";
            PORT = "8000";
            DB_HOST = "librechat-pgvector";
            DB_PORT = "5432";
            RAG_OPENAI_API_KEY = "sk-no-key-required";
            EMBEDDINGS_PROVIDER = "openai";
            EMBEDDINGS_MODEL = "nomic-embed-text";
            OPENAI_BASE_URL = "http://host.containers.internal:8083/v1";
          };
        };

        # Add SearXNG for local web search
        librechat-searxng = {
          image = "docker.io/searxng/searxng:latest";
          ports = [ "127.0.0.1:8888:8080" ];
          environment = {
            SEARXNG_BASE_URL = "http://127.0.0.1:8888/";
          };
        };
      };
    };

    services = {
      librechat = {
        credentialsFile = config.sops.secrets."librechat-env".path;
        enable = true;
        package = unstable.librechat;
        env = {
          ALLOW_REGISTRATION = "true";
          PORT = "3080";
          HOST = "127.0.0.1";
          MONGO_URI = "mongodb://127.0.0.1:27017/LibreChat";

          # RAG settings
          RAG_ENABLED = "true";
          MEILISEARCH_URL = "http://127.0.0.1:7700";
          RAG_API_URL = "http://127.0.0.1:8000";

          # Local embeddings provider for RAG
          RAG_EMBEDDING_PROVIDER = "openai";
          RAG_EMBEDDING_MODEL = "nomic-embed-text";
          OPENAI_EMBEDDING_BASE_URL = "http://127.0.0.1:8083/v1";
          OPENAI_EMBEDDING_API_KEY = "sk-no-key-required";

          # File uploads storage
          UPLOAD_STORAGE_PATH = "/var/lib/librechat/uploads";

          # Web Search (SearXNG) settings
          SEARCH_PROVIDER = "searxng";
          SEARXNG_QUERY_URL = "http://127.0.0.1:8888/search?q=<query>";
          # Enable the web search toggle directly in the UI
          ENABLE_WEB_SEARCH = "true";
        };

        settings = {
          version = "1.2.1";
          cache = true;

          fileConfig = {
            defaultLLMDeliveryPath = {
              fallback = "text";
              overrides = {
                "image/png" = "provider";
                "image/jpeg" = "provider";
                "image/jpg" = "provider";
                "image/webp" = "provider";
                "image/gif" = "provider";
              };
            };
            endpoints = {
              default = {
                defaultLLMDeliveryPath = {
                  fallback = "text";
                  overrides = {
                    "image/png" = "provider";
                    "image/jpeg" = "provider";
                    "image/jpg" = "provider";
                    "image/webp" = "provider";
                    "image/gif" = "provider";
                  };
                };
                textFallbackWithoutTools = true;
              };
              "llama.cpp" = {
                defaultLLMDeliveryPath = {
                  fallback = "text";
                  overrides = {
                    "image/png" = "provider";
                    "image/jpeg" = "provider";
                    "image/jpg" = "provider";
                    "image/webp" = "provider";
                    "image/gif" = "provider";
                  };
                };
                textFallbackWithoutTools = true;
              };
            };
          };

          endpoints.custom = [
            {
              name = "llama.cpp";
              apiKey = "sk-no-key-required";
              baseURL = "http://127.0.0.1:8083/v1";

              models = {
                fetch = false;
                default = [
                  "gemma4-26b"
                  "qwen3.6-27b"
                  "qwen3.8-27b"
                  "qwen3.6-35b"
                ];
              };

              titleConvo = true;
              titleModel = "current_model";
              vision = true;
            }
          ];
        };
      };

      llama-swap = {
        enable = true;
        port = 8083;
        settings = {
          logging.level = "info";
          performance.disabled = true;

          models = {
            "gemma4-26b" = {
              cmd = "${llama-pkg}/bin/llama-server --port \${PORT} -m ${models-folder}/gemma-4-26B-A4B-it-UD-IQ4_XS.gguf --mmproj ${models-folder}/mmproj-BF16-gemma4-26B.gguf -ngl -1 --jinja -ctk q4_0 -ctv q4_0 -c 61800";
              ttl = 10;
            };
            "gemma4-31b" = {
              cmd = "${llama-pkg}/bin/llama-server --port \${PORT} -m ${models-folder}/gemma-4-31B-it-IQ4_XS.gguf -ngl -1 --jinja -ctk q4_0 -ctv q4_0 -c 32768";
              ttl = 10;
            };
            "nomic-embed-text" = {
              cmd = "${llama-pkg}/bin/llama-server --port \${PORT} -m ${models-folder}/nomic-embed-text-v1.5.f16.gguf --embedding";
              ttl = 10;
            };
            "qwen3.6-27b" = {
              cmd = "${llama-pkg}/bin/llama-server --port \${PORT} -m ${models-folder}/Qwen3.6-27B-IQ4_XS.gguf --mmproj ${models-folder}/mmproj-BF16-qwen3.6-27B.gguf -ngl -1 -fa 1 -ctk q4_0 -ctv q4_0 -c 43008 --jinja";
              ttl = 10;
            };
            "qwen3.8-27b" = {
              cmd = "${llama-pkg}/bin/llama-server --port \${PORT} -m ${models-folder}/Qwen3.8-27B-UD-IQ4_XS.gguf --mmproj ${models-folder}/mmproj-BF16-qwen3.8-27B.gguf -ngl -1 -fa 1 -ctk q4_0 -ctv q4_0 -c 43008 --jinja";
              ttl = 10;
            };
            "qwen3.6-35b" = {
              cmd = "${llama-pkg}/bin/llama-server --port \${PORT} -m ${models-folder}/Qwen3.6-35B-A3B-UD-IQ4_XS.gguf -ngl -1 --jinja -ctk q4_0 -ctv q4_0 -c 35840";
              ttl = 10;
            };
          };
        };
      };
    };

    systemd = {
      services.llama-swap = {
        environment = {
          HSA_OVERRIDE_GFX_VERSION = "11.0.0";
        };
        serviceConfig = {
          PrivateDevices = false;
          DeviceAllow = [
            "/dev/dri/renderD128"
            "/dev/dri/card0"
            "/dev/kfd"
          ];
          BindReadOnlyPaths = [ "/run/opengl-driver" ];
          MemoryMax = "28G";
          OOMScoreAdjust = 500;
        };
      };

      tmpfiles.rules = [
        "d ${models-folder} 0775 ${username} root - -"
        "d /var/lib/librechat 0770 librechat librechat - -"
        "d /var/lib/librechat/uploads 0770 librechat librechat - -"
      ];
    };

    boot.initrd.kernelModules = [ "amdgpu" ];

    hardware.graphics.enable = true;

    users.users.${username}.extraGroups = [
      "video"
      "render"
    ];
  }

  (meta.utils.homeOrNixos {
    inherit config isHomeManager;
    options.xdg.configFile."opencode/opencode.json".text = builtins.toJSON {
      "$schema" = "https://opencode.ai/config.json";
      theme = "system";
      model = "llama-swap/qwen3.6-35b";
      provider = {
        llama-swap = {
          npm = "@ai-sdk/openai-compatible";
          name = "llama-swap";
          options = {
            baseURL = "http://127.0.0.1:8083/v1";
            apiKey = "sk-no-key-required";
          };
          models = {
            "gemma4-26b" = {
              name = "Gemma 4 26B (Local)";
            };
            "qwen3.6-27b" = {
              name = "Qwen 3.6 27B (Local)";
            };
            "qwen3.8-27b" = {
              name = "Qwen 3.8 27B (Local)";
            };
            "qwen3.6-35b" = {
              name = "Qwen 3.6 35B (Local)";
            };
          };
        };
      };
    };
  })
]
