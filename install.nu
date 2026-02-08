#!/usr/bin/env nu
# wtp installation script for Nushell

def main [] {
    print "🚀 Installing wtp (Worktree Plus) for Nushell..."
    print ""
    
    # Get paths
    let source_dir = ($env.FILE_PWD? | default (pwd))
    let wtp_file = ($source_dir | path join "wtp.nu")
    
    # Verify source exists
    if not ($wtp_file | path exists) {
        print -e "❌ Error: wtp.nu not found in current directory"
        print -e "   Please run this script from the wtp directory"
        return
    }
    
    # Determine Nushell config directory
    let nu_config_path = ($nu.config-path | path dirname)
    let scripts_dir = ($nu_config_path | path join "scripts" "wtp")
    
    print $"📁 Source: ($wtp_file)"
    print $"📁 Target: ($scripts_dir)"
    print ""
    
    # Create scripts directory
    mkdir $scripts_dir
    
    # Copy wtp.nu
    cp $wtp_file ($scripts_dir | path join "wtp.nu")
    
    print "✅ Copied wtp.nu to scripts directory"
    
    # Check if already in config
    let config_content = (open $nu.config-path --raw)
    let use_line = "use ~/.config/nushell/scripts/wtp/wtp.nu *"
    
    if ($config_content | str contains "wtp.nu") {
        print "ℹ️  wtp already referenced in config.nu"
    } else {
        # Append to config
        $"\n# wtp - Git worktree management\n($use_line)\n" | save --append $nu.config-path
        print "✅ Added wtp to config.nu"
    }
    
    print ""
    print "🎉 Installation complete!"
    print ""
    print "To start using wtp, either:"
    print "  1. Restart Nushell"
    print "  2. Run: source ~/.config/nushell/config.nu"
    print ""
    print "Then try: wtp help"
}
