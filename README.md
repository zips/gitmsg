# gitmsg

[![CI](https://github.com/zips/gitmsg/actions/workflows/ci.yml/badge.svg)](https://github.com/zips/gitmsg/actions/workflows/ci.yml)

`git msg` writes the commit message for your staged changes with an LLM. It runs on a local model through Ollama by default, so your code never leaves your machine, or on any OpenAI-compatible API.

```console
$ git add -p
$ git msg
Retry failed webhook deliveries with backoff

Deliveries that failed once were dropped. They are now retried up to five
times, waiting longer each time, and logged when they give up.
$ git msg -c        # same, then commit, with your editor open to check it
```

One Bash script. It needs `git`, `curl` and `jq`, and works on Linux and macOS, including the old Bash that macOS ships.

## Install

```bash
mkdir -p ~/.local/bin
curl -fsSL https://raw.githubusercontent.com/zips/gitmsg/main/git-msg -o ~/.local/bin/git-msg
chmod +x ~/.local/bin/git-msg
```

Any file called `git-msg` on your `PATH` becomes `git msg`. Then pick a model:

```bash
ollama pull llama3.2              # the default: local, free, private
```

or a hosted one:

```bash
git config --global gitmsg.url https://api.openai.com/v1
git config --global gitmsg.model gpt-4o-mini
git config --global gitmsg.keyEnv OPENAI_API_KEY    # the name of the variable, not the key
```

## Use

```bash
git msg                      # print a message for what is staged
git msg -c                   # commit with it, checking it in your editor first
git msg -y                   # commit with it straight away
git msg --conventional       # feat(api): ..., fix: ..., and so on
git msg --hint "customers asked for CSV export"    # say why; the diff only shows what
git msg --dry-run            # show exactly what would be sent, and send nothing
git msg --hook install       # plain `git commit` now opens with a suggested message
```

The hook only fills in commits where you didn't give a message: `git commit -m`, merges, amends and templates are left alone. If the model can't be reached, the commit carries on without a suggestion.

## What it sends

The list of changed files, the staged diff (lock files and minified files left out, cut at 12,000 characters), and the subjects of your last 10 commits so the message matches your project's style. Nothing else from the repository.

Before sending, it looks through the added lines for API keys (OpenAI, Anthropic, AWS, GitHub, Slack, Google), private keys and `password = "..."`-style assignments. If it finds one, it stops, shows the first characters, and sends nothing; `--allow-secrets` overrides that when it is a false alarm. Use `--dry-run` to see the full request.

## Settings

Use `git config` (add `--global` for every repository) or environment variables:

| git config | Environment | Default | |
| --- | --- | --- | --- |
| `gitmsg.url` | `GITMSG_URL` | `http://localhost:11434/v1` | Any OpenAI-compatible API, ending in `/v1` |
| `gitmsg.model` | `GITMSG_MODEL` | `llama3.2` | |
| `gitmsg.keyEnv` | `GITMSG_KEY_ENV` | | Name of the variable that holds the API key |
| `gitmsg.style` | `GITMSG_STYLE` | `plain` | `conventional` for Conventional Commits |
| `gitmsg.language` | `GITMSG_LANGUAGE` | `English` | Language of the message |
| `gitmsg.maxChars` | `GITMSG_MAX_CHARS` | `12000` | Most characters of diff to send |

It works with Ollama, LM Studio, llama.cpp's server, OpenAI, OpenRouter, Groq, Together and others that accept `/chat/completions`. Replies wrapped in code fences or quotes, and the `<think>` sections some reasoning models add, are cleaned up.

## Tests

```bash
bats test
```

The tests run `git msg` in throwaway repositories against a stand-in API server, on Linux and macOS.

MIT licensed.
