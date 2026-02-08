# wtp - Worktree Plus for Nushell
# A powerful Git worktree management tool

# Get main worktree path
def wtp-get-main-worktree-path [] {
    let git_common_dir = (git rev-parse --git-common-dir | complete)
    if $git_common_dir.exit_code != 0 {
        return null
    }
    
    let dir = ($git_common_dir.stdout | str trim)
    
    # If ends with .git, get parent directory
    if ($dir | str ends-with "/.git") or $dir == ".git" {
        let parent = ($dir | path dirname)
        if $parent == "." {
            pwd
        } else if ($parent | str starts-with "/") {
            $parent
        } else {
            (pwd) | path join $parent | path expand
        }
    } else {
        $dir
    }
}

# Find the config file path
def wtp-find-config [] {
    let main_path = (wtp-get-main-worktree-path)
    if $main_path == null {
        return null
    }
    
    # Check primary path: {GIT_ROOT}/.wtp.yml
    let primary_path = ($main_path | path join ".wtp.yml")
    if ($primary_path | path exists) {
        return $primary_path
    }
    
    # Check secondary path: {GIT_ROOT}/.config/.wtp.yml
    let secondary_path = ($main_path | path join ".config" ".wtp.yml")
    if ($secondary_path | path exists) {
        return $secondary_path
    }
    
    null
}

# Load config and return base_dir
def wtp-load-config [] {
    let default_base_dir = "../worktrees"
    
    let config_file = (wtp-find-config)
    if $config_file == null {
        return $default_base_dir
    }
    
    # Parse base_dir from YAML (simple parsing)
    let content = (open $config_file --raw)
    let base_dir = ($content 
        | lines 
        | where {|line| $line =~ '^\s*base_dir:' }
        | first
        | default ""
        | str replace --regex '.*base_dir:\s*' ''
        | str replace --all '"' ''
        | str replace --all "'" ''
        | str trim)
    
    if ($base_dir | is-empty) {
        $default_base_dir
    } else {
        $base_dir
    }
}

# Parse worktrees into structured data
def wtp-parse-worktrees [] {
    let output = (git worktree list --porcelain | complete)
    if $output.exit_code != 0 {
        return []
    }
    
    let lines = ($output.stdout | lines)
    mut worktrees = []
    mut current_path = ""
    mut current_branch = ""
    mut current_head = ""
    mut is_first = true
    
    for line in $lines {
        if ($line | is-empty) {
            if not ($current_path | is-empty) {
                let is_main = $is_first
                $worktrees = ($worktrees | append {
                    path: $current_path
                    branch: $current_branch
                    head: $current_head
                    is_main: $is_main
                })
                if $is_first { $is_first = false }
            }
            $current_path = ""
            $current_branch = ""
            $current_head = ""
        } else if ($line | str starts-with "worktree ") {
            $current_path = ($line | str replace "worktree " "")
        } else if ($line | str starts-with "HEAD ") {
            $current_head = ($line | str replace "HEAD " "")
        } else if ($line | str starts-with "branch refs/heads/") {
            $current_branch = ($line | str replace "branch refs/heads/" "")
        } else if $line == "detached" {
            $current_branch = "detached"
        }
    }
    
    # Handle last entry
    if not ($current_path | is-empty) {
        $worktrees = ($worktrees | append {
            path: $current_path
            branch: $current_branch
            head: $current_head
            is_main: $is_first
        })
    }
    
    $worktrees
}

# Get worktree name from path
def wtp-get-worktree-name [wt_path: string, is_main: bool] {
    if $is_main {
        return "@"
    }
    
    let main_path = (wtp-get-main-worktree-path)
    let base_dir_rel = (wtp-load-config)
    
    # Make base_dir absolute
    let base_dir = if ($base_dir_rel | str starts-with "/") {
        $base_dir_rel
    } else {
        $main_path | path join $base_dir_rel | path expand
    }
    
    let abs_wt_path = ($wt_path | path expand)
    
    # Try to compute relative path from base_dir
    if ($abs_wt_path | str starts-with $"($base_dir)/") {
        $abs_wt_path | str replace $"($base_dir)/" ""
    } else {
        $wt_path | path basename
    }
}

# Check if worktree is managed
def wtp-is-managed [wt_path: string, is_main: bool] {
    if $is_main {
        return true
    }
    
    let main_path = (wtp-get-main-worktree-path)
    let base_dir_rel = (wtp-load-config)
    
    # Make base_dir absolute
    let base_dir = if ($base_dir_rel | str starts-with "/") {
        $base_dir_rel
    } else {
        $main_path | path join $base_dir_rel | path expand
    }
    
    let abs_wt_path = ($wt_path | path expand)
    
    $abs_wt_path | str starts-with $"($base_dir)/"
}

# Resolve worktree path from branch name
def wtp-resolve-worktree-path [branch_name: string] {
    let main_path = (wtp-get-main-worktree-path)
    let base_dir_rel = (wtp-load-config)
    
    # Make base_dir absolute if relative
    let base_dir = if ($base_dir_rel | str starts-with "/") {
        $base_dir_rel
    } else {
        $main_path | path join $base_dir_rel
    }
    
    $base_dir | path join $branch_name | path expand
}

# Resolve branch (check local then remote)
def wtp-resolve-branch [branch: string] {
    # Check if exists locally
    let local_check = (git show-ref --verify --quiet $"refs/heads/($branch)" | complete)
    if $local_check.exit_code == 0 {
        return { branch: $branch, error: null }
    }
    
    # Check remotes
    let remote_branches = (git for-each-ref --format='%(refname:short)' $"refs/remotes/*/($branch)" | complete)
    if $remote_branches.exit_code != 0 {
        return { branch: null, error: $"Branch '($branch)' not found" }
    }
    
    let branches = ($remote_branches.stdout | lines | where {|l| not ($l | is-empty)})
    let count = ($branches | length)
    
    if $count == 0 {
        { branch: null, error: $"Branch '($branch)' not found in local or remote branches" }
    } else if $count == 1 {
        { branch: ($branches | first), error: null }
    } else {
        let remotes = ($branches | each {|rb| $rb | split column "/" | get column1 | first } | uniq | str join ", ")
        { branch: null, error: $"Branch '($branch)' exists in multiple remotes: ($remotes). Please specify the remote explicitly." }
    }
}

# Execute a single hook
def wtp-execute-hook [hook_type: string, from: string, to: string, cmd: string, main_path: string, wt_path: string] {
    if ($hook_type | is-empty) {
        return
    }
    
    match $hook_type {
        "copy" => {
            if not ($from | is-empty) and not ($to | is-empty) {
                let src = ($main_path | path join $from)
                let dst = ($wt_path | path join $to)
                if ($src | path exists) {
                    print $"  → Copying ($from) to ($to)"
                    if ($src | path type) == "dir" {
                        cp -r $src $dst
                    } else {
                        mkdir ($dst | path dirname)
                        cp $src $dst
                    }
                } else {
                    print $"  ⚠ Warning: Source '($from)' not found, skipping copy"
                }
            }
        }
        "command" => {
            if not ($cmd | is-empty) {
                print $"  → Running: ($cmd)"
                cd $wt_path
                nu -c $cmd
            }
        }
    }
}

# Run post-create hooks
def wtp-run-hooks [wt_path: string] {
    let main_path = (wtp-get-main-worktree-path)
    let config_file = (wtp-find-config)
    
    if $config_file == null {
        return
    }
    
    print ""
    print "Executing post-create hooks..."
    
    let content = (open $config_file --raw | lines)
    mut in_post_create = false
    mut current_type = ""
    mut current_from = ""
    mut current_to = ""
    mut current_command = ""
    
    for line in $content {
        let trimmed = ($line | str trim)
        
        # Skip empty lines and comments
        if ($trimmed | is-empty) or ($trimmed | str starts-with "#") {
            continue
        }
        
        # Check for post_create section
        if ($line =~ 'post_create:') {
            $in_post_create = true
            continue
        }
        
        if $in_post_create {
            # Check if we've left hooks section (non-indented line)
            if ($line =~ '^[a-z]') {
                $in_post_create = false
                continue
            }
            
            # Parse hook entries
            if ($line =~ '- type:') {
                # Execute previous hook if exists
                wtp-execute-hook $current_type $current_from $current_to $current_command $main_path $wt_path
                
                $current_type = ($line | str replace --regex '.*type:\s*' '' | str trim | str replace --all '"' '' | str replace --all "'" '')
                $current_from = ""
                $current_to = ""
                $current_command = ""
            } else if ($line =~ '\s+from:') {
                $current_from = ($line | str replace --regex '.*from:\s*' '' | str trim | str replace --all '"' '' | str replace --all "'" '')
            } else if ($line =~ '\s+to:') {
                $current_to = ($line | str replace --regex '.*to:\s*' '' | str trim | str replace --all '"' '' | str replace --all "'" '')
            } else if ($line =~ '\s+command:') {
                $current_command = ($line | str replace --regex '.*command:\s*' '' | str trim | str replace --all '"' '' | str replace --all "'" '')
            }
        }
    }
    
    # Execute last hook
    wtp-execute-hook $current_type $current_from $current_to $current_command $main_path $wt_path
    
    print "✓ All hooks executed successfully"
}

# Print help message
def wtp-help [] {
    print "wtp (Worktree Plus) - Enhanced Git worktree management"
    print ""
    print "Usage: wtp <command> [options] [arguments]"
    print ""
    print "Commands:"
    print "  add <branch>          Create worktree from existing branch"
    print "  add -b <new-branch>   Create worktree with new branch"
    print "  list, ls              List all worktrees"
    print "  remove, rm <name>     Remove a worktree"
    print "  branches              Manage branches"
    print "  cd [name]             Change to worktree directory (@ for main)"
    print "  init                  Initialize .wtp.yml configuration"
    print "  init --config-dir     Initialize in .config/.wtp.yml"
    print "  help                  Show this help message"
    print "  version               Show version information"
    print ""
    print "Examples:"
    print "  wtp add feature/auth             # Create worktree from branch"
    print "  wtp add -b feature/new           # Create new branch and worktree"
    print "  wtp list                         # Show all worktrees"
    print "  wtp cd feature/auth              # Navigate to worktree"
    print "  wtp add -b feature/new --no-cd   # Create but don't cd to new worktree"
    print "  wtp cd                           # Navigate to main worktree"
    print "  wtp remove feature/old           # Remove a worktree"
    print "  wtp remove --with-branch feature # Also delete the branch"
    print "  wtp branches -d feature/old      # Delete a branch"
    print "  wtp branches -d --all            # Delete all merged branches"
    print "  wtp branches -D --all            # Force delete all non-main branches"
}

# Print version
def wtp-version [] {
    print "wtp (nu) 0.0.7"
}

# wtp add command
export def "wtp add" [
    branch?: string          # Branch name (existing or base for -b)
    --branch (-b): string    # Create new branch with this name
    --force (-f)             # Force creation
    --no-cd                  # Don't cd to new worktree
] {
    let new_branch = $branch
    let commitish = $branch
    
    # Validate input
    if ($branch == null) and ($branch == null) {
        print -e "Error: Branch name required"
        print -e "Usage: wtp add <existing-branch> | wtp add -b <new-branch> [commit]"
        return
    }
    
    # Determine actual branch name for path
    let path_branch = if ($branch != null) { $branch } else { $branch }
    
    # Resolve worktree path
    let wt_path = (wtp-resolve-worktree-path $path_branch)
    
    # Build git command args
    mut git_args = ["worktree", "add"]
    if $force {
        $git_args = ($git_args | append "--force")
    }
    if ($branch != null) {
        $git_args = ($git_args | append ["-b", $branch])
    }
    $git_args = ($git_args | append $wt_path)
    
    # Add commitish or branch
    if ($branch != null) {
        if ($commitish != null) {
            $git_args = ($git_args | append $commitish)
        } else if ($branch != null) {
            $git_args = ($git_args | append $branch)
        }
    } else if ($branch != null) {
        let resolved = (wtp-resolve-branch $branch)
        if $resolved.error != null {
            print -e $"Error: ($resolved.error)"
            return
        }
        $git_args = ($git_args | append $resolved.branch)
    }
    
    # Execute git worktree add
    let result = (git ...$git_args | complete)
    if $result.exit_code != 0 {
        print -e $result.stderr
        return
    }
    
    # Execute post-create hooks
    wtp-run-hooks $wt_path
    
    # Success message
    print ""
    print "✅ Worktree created successfully!"
    print ""
    print $"📁 Location: ($wt_path)"
    print $"🌿 Branch: ($path_branch)"
    print ""
    print "💡 To switch to the new worktree, run:"
    print $"   wtp cd ($path_branch)"
    
    if not $no_cd {
        cd $wt_path
    }
}

# wtp list command
export def "wtp list" [
    --quiet (-q)    # Only output worktree names
    --compact (-c)  # Compact output
] {
    # Check if in git repository
    let git_check = (git rev-parse --git-dir | complete)
    if $git_check.exit_code != 0 {
        print -e "Error: Not in a git repository"
        return
    }
    
    let worktrees = (wtp-parse-worktrees)
    if ($worktrees | length) == 0 {
        if not $quiet {
            print "No worktrees found"
        }
        return
    }
    
    let cwd = (pwd)
    
    if $quiet {
        for wt in $worktrees {
            let name = (wtp-get-worktree-name $wt.path $wt.is_main)
            print $name
        }
    } else {
        # Table format
        let rows = ($worktrees | each {|wt|
            let name = (wtp-get-worktree-name $wt.path $wt.is_main)
            let display_name = if $wt.path == $cwd { $"($name)*" } else { $name }
            let status = if (wtp-is-managed $wt.path $wt.is_main) { "managed" } else { "unmanaged" }
            let branch_display = if ($wt.branch | is-empty) {
                "(no branch)"
            } else if $wt.branch == "detached" {
                "(detached HEAD)"
            } else {
                $wt.branch
            }
            let head_short = ($wt.head | str substring 0..8)
            
            {
                PATH: $display_name
                BRANCH: $branch_display
                STATUS: $status
                HEAD: $head_short
            }
        })
        
        $rows | table
    }
}

# Alias for wtp list
export def "wtp ls" [
    --quiet (-q)
    --compact (-c)
] {
    wtp list --quiet=$quiet --compact=$compact
}

# wtp remove command
export def "wtp remove" [
    name: string               # Worktree name to remove
    --force (-f)               # Force removal
    --with-branch              # Also delete the branch
    --force-branch             # Force delete the branch
] {
    if $force_branch and not $with_branch {
        print -e "Error: --force-branch requires --with-branch"
        return
    }
    
    # Check if in git repository
    let git_check = (git rev-parse --git-dir | complete)
    if $git_check.exit_code != 0 {
        print -e "Error: Not in a git repository"
        return
    }
    
    # Find target worktree
    let worktrees = (wtp-parse-worktrees)
    mut target_path = ""
    mut target_branch = ""
    
    for wt in $worktrees {
        if $wt.is_main {
            continue
        }
        
        let wt_name = (wtp-get-worktree-name $wt.path $wt.is_main)
        
        if $wt_name == $name or $wt.branch == $name or ($wt.path | path basename) == $name {
            $target_path = $wt.path
            $target_branch = $wt.branch
            break
        }
    }
    
    if ($target_path | is-empty) {
        print -e $"Error: Worktree '($name)' not found"
        return
    }
    
    # Check if we're inside the worktree
    let cwd = (pwd)
    if $cwd == $target_path or ($cwd | str starts-with $"($target_path)/") {
        print -e "Error: Cannot remove worktree you are currently in"
        print -e "Please change to a different directory first."
        return
    }
    
    # Remove worktree
    mut git_args = ["worktree", "remove"]
    if $force {
        $git_args = ($git_args | append "--force")
    }
    $git_args = ($git_args | append $target_path)
    
    let result = (git ...$git_args | complete)
    if $result.exit_code != 0 {
        print -e $result.stderr
        return
    }
    
    print $"Removed worktree '($name)' at ($target_path)"
    
    # Remove branch if requested
    if $with_branch and not ($target_branch | is-empty) and $target_branch != "detached" {
        let branch_flag = if $force_branch { "-D" } else { "-d" }
        let branch_result = (git branch $branch_flag $target_branch | complete)
        if $branch_result.exit_code == 0 {
            print $"Removed branch '($target_branch)'"
        } else {
            print -e $"Warning: Could not remove branch '($target_branch)'. It may not be fully merged."
            print -e "Use --force-branch to force deletion."
        }
    }
}

# Alias for wtp remove
export def "wtp rm" [
    name: string
    --force (-f)
    --with-branch
    --force-branch
] {
    wtp remove $name --force=$force --with-branch=$with_branch --force-branch=$force_branch
}

# wtp cd command
export def --env "wtp cd" [name?: string] {
    let wt_name = if ($name == null) { "@" } else { $name | str replace --regex '\*$' '' }
    
    # Check if in git repository
    let git_check = (git rev-parse --git-dir | complete)
    if $git_check.exit_code != 0 {
        print -e "Error: Not in a git repository"
        return
    }
    
    let worktrees = (wtp-parse-worktrees)
    mut target_path = ""
    
    for wt in $worktrees {
        let name = (wtp-get-worktree-name $wt.path $wt.is_main)
        
        if $name == $wt_name {
            $target_path = $wt.path
            break
        } else if $wt.branch == $wt_name {
            $target_path = $wt.path
            break
        } else if ($wt.path | path basename) == $wt_name {
            $target_path = $wt.path
            break
        } else if $wt_name == "root" and $wt.is_main {
            $target_path = $wt.path
            break
        }
    }
    
    if ($target_path | is-empty) {
        print -e $"Error: Worktree '($wt_name)' not found"
        print "Available worktrees:"
        for wt in $worktrees {
            if (wtp-is-managed $wt.path $wt.is_main) {
                print $"  - (wtp-get-worktree-name $wt.path $wt.is_main)"
            }
        }
        return
    }
    
    cd $target_path
}

# wtp init command
export def "wtp init" [
    --config-dir  # Create in .config directory
] {
    # Check if in git repository
    let git_check = (git rev-parse --git-dir | complete)
    if $git_check.exit_code != 0 {
        print -e "Error: Not in a git repository"
        return
    }
    
    let repo_path = (git rev-parse --show-toplevel | str trim)
    
    # Check if config already exists
    let existing_config = (wtp-find-config)
    if $existing_config != null {
        print -e $"Error: Configuration file already exists: ($existing_config)"
        return
    }
    
    # Determine config path
    let config_path = if $config_dir {
        mkdir ($repo_path | path join ".config")
        $repo_path | path join ".config" ".wtp.yml"
    } else {
        $repo_path | path join ".wtp.yml"
    }
    
    # Create configuration file
    let config_content = '# Worktree Plus Configuration
version: "1.0"

# Default settings for worktrees
defaults:
  # Base directory for worktrees (relative to repository root)
  base_dir: ../worktrees

# Hooks that run after creating a worktree
hooks:
  post_create:
    # Example: Copy gitignored files from MAIN worktree to new worktree
    # Note: '\''from'\'' is relative to main worktree, '\''to'\'' is relative to new worktree
    # - type: copy
    #   from: .env        # Copy actual .env file (gitignored)
    #   to: .env

    # Example: Run a command to show all worktrees
    - type: command
      command: wtp list

    # More examples (commented out):
    
    # Copy AI context files (typically gitignored):
    # - type: copy
    #   from: .claude     # Claude AI context
    #   to: .claude
    # - type: copy
    #   from: .cursor/    # Cursor IDE settings
    #   to: .cursor/
    
    # Run setup commands:
    # - type: command
    #   command: npm install
    # - type: command
    #   command: echo "Created new worktree!"
'
    
    $config_content | save $config_path
    
    print $"Configuration file created: ($config_path)"
    print "Edit this file to customize your worktree setup."
}

# wtp branches command
export def "wtp branches" [
    branch_name?: string    # Branch name to list or delete
    --delete (-d)           # Delete branch
    --force-delete (-D)     # Force delete branch
    --all                   # Delete all merged (or all non-main with -D) branches
] {
    # Check if in git repository
    let git_check = (git rev-parse --git-dir | complete)
    if $git_check.exit_code != 0 {
        print -e "Error: Not in a git repository"
        return
    }
    
    if $delete or $force_delete {
        if $all {
            let current_branch = (git branch --show-current | str trim)
            mut branches_to_delete = []
            
            if $force_delete {
                let all_branches = (git for-each-ref --format='%(refname:short)' refs/heads/ | lines)
                for b in $all_branches {
                    if $b != "main" and $b != "master" and $b != $current_branch {
                        $branches_to_delete = ($branches_to_delete | append $b)
                    }
                }
            } else {
                let merged_branches = (git branch --merged | lines | each {|l| $l | str trim | str replace --regex '^\* ' '' })
                for b in $merged_branches {
                    if $b != "main" and $b != "master" and $b != $current_branch {
                        $branches_to_delete = ($branches_to_delete | append $b)
                    }
                }
            }
            
            if ($branches_to_delete | length) == 0 {
                print "No branches to delete."
                return
            }
            
            # De-duplicate
            $branches_to_delete = ($branches_to_delete | uniq)
            
            print "Deleting branches:"
            for b in $branches_to_delete {
                print $"  - ($b)"
            }
            
            let flag = if $force_delete { "-D" } else { "-d" }
            for b in $branches_to_delete {
                git branch $flag $b
            }
        } else {
            # Single branch deletion
            if ($branch_name == null) {
                print -e "Error: Branch name required for deletion"
                return
            }
            
            let flag = if $force_delete { "-D" } else { "-d" }
            git branch $flag $branch_name
        }
    } else {
        # Default behavior - list branches
        if ($branch_name != null) {
            git branch --list $branch_name
        } else {
            git branch
        }
    }
}

# Main wtp command
export def wtp [command?: string, ...args: string] {
    if ($command == null) {
        wtp-help
        return
    }
    
    match $command {
        "help" | "-h" | "--help" => { wtp-help }
        "version" | "-v" | "--version" => { wtp-version }
        _ => {
            print -e $"Error: Unknown command '($command)'"
            print -e "Run 'wtp help' for usage."
        }
    }
}
