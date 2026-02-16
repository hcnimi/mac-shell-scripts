#!/bin/bash
#
# macos-disk-cleanup.sh - Comprehensive macOS disk cleanup utility
#
# Combines comprehensive cleanup coverage with maintainable code structure.
# Safely removes caches, application data, development artifacts, and unused versions
# with user confirmation for each item.
#

set -euo pipefail

# ============================================================================
# Colors and Formatting
# ============================================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m' # No Color

# ============================================================================
# Global State
# ============================================================================
TOTAL_BYTES_FREED=0
ITEMS_DELETED=0
ITEMS_SKIPPED=0

# ============================================================================
# Helper Functions
# ============================================================================

print_header() {
    echo ""
    echo -e "${BOLD}${BLUE}════════════════════════════════════════════════════════════${NC}"
    echo -e "${BOLD}${BLUE}  $1${NC}"
    echo -e "${BOLD}${BLUE}════════════════════════════════════════════════════════════${NC}"
}

print_section() {
    echo ""
    echo -e "${CYAN}── $1 ──${NC}"
}

# Get human-readable size of a path (returns "0B" if doesn't exist)
# Uses timeout to prevent hanging on large directories
get_size() {
    local path="$1"
    if [[ -e "$path" ]]; then
        timeout 10s du -sh "$path" 2>/dev/null | cut -f1 || echo "(large)"
    else
        echo "0B"
    fi
}

# Get size in bytes (returns 0 if doesn't exist)
get_bytes() {
    local path="$1"
    if [[ -e "$path" ]]; then
        du -s "$path" 2>/dev/null | cut -f1 | awk '{print $1 * 512}'
    else
        echo "0"
    fi
}

# Format bytes to human readable
format_bytes() {
    local bytes=$1
    if (( bytes >= 1073741824 )); then
        echo "$(echo "scale=1; $bytes / 1073741824" | bc)G"
    elif (( bytes >= 1048576 )); then
        echo "$(echo "scale=1; $bytes / 1048576" | bc)M"
    elif (( bytes >= 1024 )); then
        echo "$(echo "scale=1; $bytes / 1024" | bc)K"
    else
        echo "${bytes}B"
    fi
}

# Prompt for yes/no confirmation
confirm() {
    local prompt="$1"
    local response
    echo -ne "${YELLOW}$prompt [y/N]: ${NC}"
    read -r response
    [[ "$response" =~ ^[Yy]$ ]]
}

# Delete a path with existence check, prompt, and reporting (Pattern 1)
delete_with_prompt() {
    local path="$1"
    local description="$2"
    local warning="${3:-}"

    # Expand ~ to $HOME
    path="${path/#\~/$HOME}"

    if [[ ! -e "$path" ]]; then
        echo -e "${DIM}  ⊘ $description: not found, skipping${NC}"
        ((ITEMS_SKIPPED++))
        return 0
    fi

    local size
    size=$(get_size "$path")
    local bytes
    bytes=$(get_bytes "$path")

    echo ""
    echo -e "  ${BOLD}$description${NC}"
    echo -e "  Path: ${DIM}$path${NC}"
    echo -e "  Size: ${GREEN}$size${NC}"

    if [[ -n "$warning" ]]; then
        echo -e "  ${RED}⚠ Warning: $warning${NC}"
    fi

    if confirm "  Delete?"; then
        if rm -rf "$path" 2>/dev/null; then
            echo -e "  ${GREEN}✓ Deleted${NC}"
            TOTAL_BYTES_FREED=$((TOTAL_BYTES_FREED + bytes))
            ((ITEMS_DELETED++))
        else
            echo -e "  ${RED}✗ Failed to delete (permission denied?)${NC}"
        fi
    else
        echo -e "  ${DIM}⊘ Skipped${NC}"
        ((ITEMS_SKIPPED++))
    fi
}

# Find multiple items, show list, confirm once, delete all (Pattern 2)
delete_multi_items() {
    local description="$1"
    local find_command="$2"
    local keep_latest="${3:-false}"

    local items
    items=$(eval "$find_command" 2>/dev/null)

    if [[ -z "$items" ]]; then
        echo -e "${DIM}  ⊘ $description: not found, skipping${NC}"
        ((ITEMS_SKIPPED++))
        return 0
    fi

    # Convert to array
    local items_array=()
    while IFS= read -r line; do
        [[ -n "$line" ]] && items_array+=("$line")
    done <<< "$items"

    if [[ ${#items_array[@]} -eq 0 ]]; then
        echo -e "${DIM}  ⊘ $description: not found, skipping${NC}"
        ((ITEMS_SKIPPED++))
        return 0
    fi

    # Handle "keep latest" logic
    if [[ "$keep_latest" == "true" ]] && [[ ${#items_array[@]} -gt 1 ]]; then
        # Sort and keep last item
        local sorted_items
        sorted_items=$(printf "%s\n" "${items_array[@]}" | sort -V)
        items_array=()
        while IFS= read -r line; do
            [[ -n "$line" ]] && items_array+=("$line")
        done <<< "$sorted_items"

        local latest="${items_array[-1]}"
        unset 'items_array[-1]'

        if [[ ${#items_array[@]} -eq 0 ]]; then
            echo -e "${DIM}  ⊘ $description: only current version ($(basename "$latest")), skipping${NC}"
            ((ITEMS_SKIPPED++))
            return 0
        fi

        echo ""
        echo -e "  ${BOLD}$description${NC}"
        echo -e "  ${GREEN}Keeping latest: $(basename "$latest")${NC}"
    else
        echo ""
        echo -e "  ${BOLD}$description${NC}"
    fi

    echo -e "  ${BOLD}Found:${NC}"
    local total_size=0
    for item in "${items_array[@]}"; do
        local item_size
        item_size=$(get_size "$item")
        local item_bytes
        item_bytes=$(get_bytes "$item")
        echo -e "    • $(basename "$item"): $item_size"
        total_size=$((total_size + item_bytes))
    done

    echo -e "  ${BOLD}Total: ${GREEN}$(format_bytes $total_size)${NC}"

    if confirm "  Delete all listed items?"; then
        local deleted_count=0
        for item in "${items_array[@]}"; do
            if rm -rf "$item" 2>/dev/null; then
                ((deleted_count++))
            fi
        done
        echo -e "  ${GREEN}✓ Deleted $deleted_count items${NC}"
        TOTAL_BYTES_FREED=$((TOTAL_BYTES_FREED + total_size))
        ITEMS_DELETED=$((ITEMS_DELETED + deleted_count))
    else
        echo -e "  ${DIM}⊘ Skipped${NC}"
        ((ITEMS_SKIPPED++))
    fi
}

# Execute tool's native cleanup command with preview (Pattern 3)
run_cleanup_command() {
    local description="$1"
    local check_command="$2"
    local preview_command="${3:-}"
    local cleanup_command="$4"

    if ! eval "$check_command" &>/dev/null; then
        echo -e "${DIM}  ⊘ $description: tool not available, skipping${NC}"
        ((ITEMS_SKIPPED++))
        return 0
    fi

    echo ""
    echo -e "  ${BOLD}$description${NC}"

    if [[ -n "$preview_command" ]]; then
        echo -e "  ${BOLD}Preview:${NC}"
        local preview
        preview=$(eval "$preview_command" 2>/dev/null | head -10 || echo "No preview available")
        echo -e "${DIM}$preview${NC}"
    fi

    if confirm "  Run cleanup?"; then
        echo -e "  Running cleanup..."
        if eval "$cleanup_command" 2>/dev/null; then
            echo -e "  ${GREEN}✓ Cleanup completed${NC}"
            ((ITEMS_DELETED++))
        else
            echo -e "  ${RED}✗ Cleanup failed${NC}"
        fi
    else
        echo -e "  ${DIM}⊘ Skipped${NC}"
        ((ITEMS_SKIPPED++))
    fi
}

# Interactive version selector - show list, keep selected, delete others (Pattern 4)
select_versions_to_delete() {
    local description="$1"
    local versions_dir="$2"
    local version_pattern="${3:-*}"

    if [[ ! -d "$versions_dir" ]]; then
        echo -e "${DIM}  ⊘ $description: directory not found${NC}"
        ((ITEMS_SKIPPED++))
        return 0
    fi

    # Get list of versions
    local versions=()
    local sizes=()
    local bytes_arr=()

    while IFS= read -r -d '' dir; do
        local version
        version=$(basename "$dir")
        # Skip hidden files/directories
        [[ "$version" == .* ]] && continue
        versions+=("$version")
        sizes+=("$(get_size "$dir")")
        bytes_arr+=("$(get_bytes "$dir")")
    done < <(find "$versions_dir" -maxdepth 1 -mindepth 1 -type d -name "$version_pattern" -print0 2>/dev/null | sort -z)

    if [[ ${#versions[@]} -eq 0 ]]; then
        echo -e "${DIM}  ⊘ $description: no versions found${NC}"
        ((ITEMS_SKIPPED++))
        return 0
    fi

    echo ""
    echo -e "  ${BOLD}$description${NC}"
    echo ""
    echo -e "  ${BOLD}Installed versions:${NC}"
    echo ""

    for i in "${!versions[@]}"; do
        printf "    %2d) %-20s %s\n" "$((i+1))" "${versions[$i]}" "${sizes[$i]}"
    done

    echo ""
    echo -e "  ${YELLOW}Enter the numbers of versions to KEEP (space-separated), or 'all' to keep all:${NC}"
    echo -ne "  > "
    read -r selection

    if [[ "$selection" == "all" || -z "$selection" ]]; then
        echo -e "  ${DIM}⊘ Keeping all versions${NC}"
        ((ITEMS_SKIPPED++))
        return 0
    fi

    # Parse selection into array of indices to keep
    local keep_indices=()
    for num in $selection; do
        if [[ "$num" =~ ^[0-9]+$ ]] && (( num >= 1 && num <= ${#versions[@]} )); then
            keep_indices+=("$((num-1))")
        fi
    done

    # Delete versions not in keep list
    for i in "${!versions[@]}"; do
        local should_keep=false
        for keep_idx in "${keep_indices[@]}"; do
            if [[ "$i" -eq "$keep_idx" ]]; then
                should_keep=true
                break
            fi
        done

        if [[ "$should_keep" == false ]]; then
            local ver="${versions[$i]}"
            local ver_path="$versions_dir/$ver"
            local ver_bytes="${bytes_arr[$i]}"

            echo ""
            echo -e "  Deleting ${ver} (${sizes[$i]})..."
            if rm -rf "$ver_path" 2>/dev/null; then
                echo -e "  ${GREEN}✓ Deleted $ver${NC}"
                TOTAL_BYTES_FREED=$((TOTAL_BYTES_FREED + ver_bytes))
                ((ITEMS_DELETED++))
            else
                echo -e "  ${RED}✗ Failed to delete $ver${NC}"
            fi
        else
            echo -e "  ${DIM}⊘ Keeping ${versions[$i]}${NC}"
        fi
    done
}

# Trap handler for clean exit on CTRL+C
cleanup_on_exit() {
    echo ""
    echo -e "${YELLOW}Interrupted! Showing partial summary...${NC}"
    show_summary
    exit 130
}

show_summary() {
    print_header "Summary"
    echo ""
    echo -e "  Items deleted: ${GREEN}$ITEMS_DELETED${NC}"
    echo -e "  Items skipped: ${DIM}$ITEMS_SKIPPED${NC}"
    echo -e "  Space freed:   ${GREEN}$(format_bytes $TOTAL_BYTES_FREED)${NC}"
    echo ""
    echo -e "${BOLD}Final disk usage:${NC}"
    df -h / | head -2
    echo ""
}

# ============================================================================
# Pre-flight Checks
# ============================================================================

check_macos() {
    if [[ "$(uname)" != "Darwin" ]]; then
        echo -e "${RED}Error: This script is designed for macOS only.${NC}"
        exit 1
    fi
}

show_disk_status() {
    print_header "macOS Disk Cleanup Utility"
    echo ""
    echo -e "${BOLD}Current disk usage:${NC}"
    df -h / | head -2
}

# ============================================================================
# Main Cleanup Functions
# ============================================================================

cleanup_development_files() {
    print_section "Development Files"

    # Java heap dumps
    delete_multi_items \
        "Java heap dumps" \
        "find ~ -maxdepth 1 -name 'java_error_in_idea*.hprof' -type f"

    # Old JetBrains IDE versions
    delete_multi_items \
        "Old JetBrains IntelliJ versions" \
        "find '$HOME/Library/Application Support/JetBrains' -maxdepth 1 -name 'IntelliJIdea*' -type d" \
        "true"

    # Terraform folders
    if [[ -d "$HOME/git/mq" ]]; then
        delete_multi_items \
            "Terraform folders (~/git/mq)" \
            "find '$HOME/git/mq' -maxdepth 5 -type d -name '.terraform'"
    fi

    # Xcode derived data
    delete_with_prompt \
        "$HOME/Library/Developer/Xcode/DerivedData" \
        "Xcode Derived Data"

    # iOS simulators
    run_cleanup_command \
        "Unavailable iOS simulators" \
        "command -v xcrun" \
        "xcrun simctl list devices unavailable 2>/dev/null | grep -c 'unavailable' || echo '0'" \
        "xcrun simctl delete unavailable"
}

cleanup_application_data() {
    print_section "Application Data"

    # Trash
    delete_with_prompt \
        "~/.Trash" \
        "Trash"

    # Old Claude versions
    delete_multi_items \
        "Old Claude Code versions" \
        "find '$HOME/.local/share/claude/versions' -maxdepth 1 -mindepth 1 -type d" \
        "true"

    # Zoom cache
    delete_multi_items \
        "Zoom update packages" \
        "find '$HOME/Library/Application Support/zoom.us/AutoUpdater' -name '*.pkg' -type f"

    # HyperWhisper recordings
    delete_with_prompt \
        "$HOME/Library/Application Support/HyperWhisper/recordings" \
        "HyperWhisper recordings"

    # Chrome cache
    delete_with_prompt \
        "$HOME/Library/Caches/Google/Chrome" \
        "Chrome cache" \
        "Close Chrome before clearing"

    # Application logs
    local log_dir="$HOME/Library/Logs"
    if [[ -d "$log_dir" ]]; then
        local size
        size=$(get_size "$log_dir")

        echo ""
        echo -e "  ${BOLD}Application logs${NC}"
        echo -e "  Path: ${DIM}$log_dir${NC}"
        echo -e "  Size: ${GREEN}$size${NC}"

        if confirm "  Clear application logs?"; then
            local skipped=0
            local deleted=0
            for item in "$log_dir"/*; do
                [[ -e "$item" ]] || continue
                if [[ -w "$item" ]]; then
                    if rm -rf "$item" 2>/dev/null; then
                        ((deleted++))
                    fi
                else
                    ((skipped++))
                fi
            done
            echo -e "  ${GREEN}✓ Deleted $deleted items${NC}"
            [[ "$skipped" -gt 0 ]] && echo -e "  ${YELLOW}⚠ Skipped $skipped system-owned items${NC}"
            ((ITEMS_DELETED++))
        else
            echo -e "  ${DIM}⊘ Skipped${NC}"
            ((ITEMS_SKIPPED++))
        fi
    else
        echo -e "${DIM}  ⊘ Application logs: not found${NC}"
        ((ITEMS_SKIPPED++))
    fi

    # VSCode and Slack (destructive - require reinstallation)
    delete_with_prompt \
        "$HOME/Library/Application Support/Code" \
        "VSCode Application Support" \
        "Extensions will need to be reinstalled"

    delete_with_prompt \
        "~/.vscode" \
        "VSCode extensions directory" \
        "Extensions will need to be reinstalled"

    delete_with_prompt \
        "$HOME/Library/Application Support/Slack" \
        "Slack application data" \
        "Downloaded files and cached messages will be lost"
}

cleanup_caches() {
    print_section "Caches (Safe to delete - auto-regenerated)"

    # User cache with huggingface exclusion
    local user_cache="$HOME/.cache"
    if [[ -d "$user_cache" ]]; then
        local cache_items
        cache_items=$(find "$user_cache" -mindepth 1 -maxdepth 1 ! -name 'huggingface' 2>/dev/null)

        if [[ -n "$cache_items" ]]; then
            echo ""
            echo -e "  ${BOLD}User cache (~/.cache)${NC}"
            echo -e "  ${BOLD}Found (excluding huggingface):${NC}"

            local total_size=0
            while IFS= read -r item; do
                [[ -z "$item" ]] && continue
                local item_size
                item_size=$(timeout 10s du -sh "$item" 2>/dev/null | cut -f1)
                [[ -z "$item_size" ]] && item_size="(large)"
                echo -e "    • $(basename "$item"): $item_size"
                local item_bytes
                item_bytes=$(get_bytes "$item")
                total_size=$((total_size + item_bytes))
            done <<< "$cache_items"

            echo -e "  ${BOLD}Total: ${GREEN}$(format_bytes $total_size)${NC}"

            # Show huggingface size separately if it exists
            if [[ -d "$user_cache/huggingface" ]]; then
                local hf_size
                hf_size=$(get_size "$user_cache/huggingface")
                echo -e "  ${YELLOW}Keeping: huggingface ($hf_size) - contains ML model downloads${NC}"
            fi

            if confirm "  Clear ~/.cache (except huggingface)?"; then
                find "$user_cache" -mindepth 1 -maxdepth 1 ! -name 'huggingface' -exec rm -rf {} +
                echo -e "  ${GREEN}✓ Deleted${NC}"
                TOTAL_BYTES_FREED=$((TOTAL_BYTES_FREED + total_size))
                ((ITEMS_DELETED++))
            else
                echo -e "  ${DIM}⊘ Skipped${NC}"
                ((ITEMS_SKIPPED++))
            fi
        else
            echo -e "${DIM}  ⊘ User cache: only huggingface present${NC}"
            ((ITEMS_SKIPPED++))
        fi
    else
        echo -e "${DIM}  ⊘ User cache: not found${NC}"
        ((ITEMS_SKIPPED++))
    fi

    # JetBrains caches
    delete_with_prompt \
        "$HOME/Library/Caches/JetBrains" \
        "JetBrains IDE caches"

    # Google caches
    delete_with_prompt \
        "$HOME/Library/Caches/Google" \
        "Google Chrome caches"

    # AWS cache
    delete_with_prompt \
        "$HOME/Library/Caches/aws" \
        "AWS CLI cache"

    # Claude Desktop updater cache
    delete_with_prompt \
        "$HOME/Library/Caches/com.anthropic.claudefordesktop.ShipIt" \
        "Claude Desktop updater cache"

    # pip cache
    delete_with_prompt \
        "$HOME/Library/Caches/pip" \
        "Python pip cache"

    # npm cache
    delete_with_prompt \
        "~/.npm" \
        "Node.js npm cache"
}

cleanup_package_managers() {
    print_section "Package Managers"

    # Homebrew
    run_cleanup_command \
        "Homebrew cleanup" \
        "command -v brew" \
        "brew cleanup --dry-run 2>/dev/null | tail -5" \
        "brew cleanup --prune=all"

    # npm
    run_cleanup_command \
        "npm cache cleanup" \
        "command -v npm" \
        "du -sh ~/.npm 2>/dev/null | cut -f1 || echo 'Size unknown'" \
        "npm cache clean --force"

    # pip
    run_cleanup_command \
        "pip cache cleanup" \
        "command -v pip" \
        "du -sh ~/Library/Caches/pip 2>/dev/null | cut -f1 || echo 'Size unknown'" \
        "pip cache purge"

    # Go modules
    run_cleanup_command \
        "Go module cache cleanup" \
        "command -v go" \
        "du -sh ~/go/pkg/mod 2>/dev/null | cut -f1 || echo 'Size unknown'" \
        "go clean -modcache"

    # Docker
    run_cleanup_command \
        "Docker system cleanup" \
        "docker info" \
        "docker system df 2>/dev/null" \
        "docker system prune -f"

    # pyenv Python versions (interactive selector)
    if command -v pyenv &>/dev/null; then
        select_versions_to_delete \
            "Python versions (pyenv)" \
            "$HOME/.pyenv/versions"
    else
        echo -e "${DIM}  ⊘ pyenv: not installed, skipping${NC}"
        ((ITEMS_SKIPPED++))
    fi
}

# ============================================================================
# Main
# ============================================================================

main() {
    # Set up signal trap
    trap cleanup_on_exit SIGINT SIGTERM

    # Pre-flight
    check_macos
    show_disk_status

    # Run cleanup sections
    cleanup_development_files
    cleanup_application_data
    cleanup_caches
    cleanup_package_managers

    # Show summary
    show_summary

    echo -e "${GREEN}Cleanup complete!${NC}"
}

main "$@"
