# wtp (Worktree Plus) for Nushell

A powerful Git worktree management tool for Nushell.

## Installation

### Quick Install

Run the installation script:

```bash
nu install.nu
```

### Manual Installation

1. Clone or copy the `wtp` directory to a location of your choice:
   ```bash
   git clone https://github.com/your-repo/wtp.nu.git ~/.config/nushell/scripts/wtp
   ```

2. Add to your `config.nu` (usually at `~/.config/nushell/config.nu`):
   ```nu
   use ~/.config/nushell/scripts/wtp/wtp.nu *
   ```

3. Restart Nushell or run:
   ```nu
   source ~/.config/nushell/config.nu
   ```

## Commands

| Command | Description |
|---------|-------------|
| `wtp add <branch>` | Create worktree from existing branch |
| `wtp add -b <name>` | Create worktree with new branch |
| `wtp list` / `wtp ls` | List all worktrees |
| `wtp remove <name>` / `wtp rm <name>` | Remove a worktree |
| `wtp cd [name]` | Change to worktree (default: main `@`) |
| `wtp init` | Initialize `.wtp.yml` configuration |
| `wtp branches` | Manage branches |
| `wtp help` | Show help |
| `wtp version` | Show version |

## Usage Examples

```nu
# Create worktree from existing branch
wtp add feature/auth

# Create new branch and worktree
wtp add -b feature/new-feature

# Create worktree without auto-cd
wtp add -b feature/test --no-cd

# List all worktrees
wtp list

# Navigate to a worktree
wtp cd feature/auth

# Navigate to main worktree
wtp cd @
# or just
wtp cd

# Remove a worktree
wtp remove feature/old

# Remove worktree and its branch
wtp remove --with-branch feature/old

# Delete a merged branch
wtp branches -d feature/done

# Delete all merged branches (except main/master)
wtp branches -d --all

# Force delete all non-main branches
wtp branches -D --all
```

## Configuration

Initialize a `.wtp.yml` config file in your repo:

```nu
wtp init
# or in .config directory
wtp init --config-dir
```

Example `.wtp.yml`:

```yaml
version: "1.0"

defaults:
  # Base directory for worktrees (relative to repo root)
  base_dir: ../worktrees

hooks:
  post_create:
    # Copy files from main worktree
    - type: copy
      from: .env
      to: .env
    
    # Run commands
    - type: command
      command: npm install
```

## Requirements

- Nushell 0.90+
- Git

## License

MIT
