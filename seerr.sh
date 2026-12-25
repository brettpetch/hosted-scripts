#!/bin/bash
# thx flyingsausages and swizzin team
# based on the overseerr install script
export user=$(whoami)
mkdir -p $HOME/.logs/
touch $HOME/.logs/seerr.log
export log="$HOME/.logs/seerr.log"

function _deps() {
    ## Function for installing nvm.
    if [[ ! -d "$HOME/.nvm" ]]; then
        echo "Installing node"
        curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/refs/heads/master/install.sh | bash >> "$log" 2>&1
        echo "nvm installed."
    else
        echo "nvm is already installed."
    fi
    export NVM_DIR="$([ -z "${XDG_CONFIG_HOME-}" ] && printf %s "${HOME}/.nvm" || printf %s "${XDG_CONFIG_HOME}/nvm")"
    [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh" # This loads nvm
    nvm install 22 >> "$log" 2>&1 || {
        echo "node failed to install"
        exit 1
    }
    nvm use 22 >> "$log" 2>&1 || {
        echo "Failed to select Node 22"
        exit 1
    }
    echo "Node 22 installed and selected."
    echo "Installing pnpm"
    npm install -g pnpm >> "$log" 2>&1 || {
        echo "pnpm failed to install"
        exit 1
    }
    source "$HOME/.bashrc"
    nvm use 22 >> "$log" 2>&1 || {
        echo "Failed to select Node 22"
        exit 1
    }
    echo "pnpm installed."
}

function _seerr_install() {
    echo "Downloading and extracting source code"
    dlurl="$(curl -sS https://api.github.com/repos/seerr-team/seerr/releases/latest | jq .tarball_url -r)"
    wget "$dlurl" -q -O /home/${user}/seerr.tar.gz >> "$log" 2>&1 || {
        echo "Download failed"
        exit 1
    }
    mkdir -p $HOME/seerr
    tar --strip-components=1 -C $HOME/seerr -xzvf /home/${user}/seerr.tar.gz >> "$log" 2>&1
    rm /home/${user}/seerr.tar.gz
    echo "Code extracted"

    # Changing baseurl before build
    # export seerr_BASEURL='/baseurl'

    echo "Installing dependencies via pnpm (this might take a while)"
    if ! (cd "$HOME/seerr" && CYPRESS_INSTALL_BINARY=0 npm_config_build_from_source=true pnpm install --frozen-lockfile) >> "$log" 2>&1; then
        echo "Failed to install dependencies"
        exit 1
    fi
    echo "Dependencies installed"

    echo "Building SQLite native module from source for this system"
    if ! (cd "$HOME/seerr" && npm_config_build_from_source=true pnpm rebuild sqlite3) >> "$log" 2>&1; then
        echo "Failed to rebuild SQLite. See $log for details."
        exit 1
    fi
    if ! (cd "$HOME/seerr" && node -e 'require("sqlite3")') >> "$log" 2>&1; then
        echo "SQLite failed to load under Node $(node --version). See $log for details."
        exit 1
    fi
    echo "SQLite native module is ready"

    echo "Building seerr (this might take a while)"
    # Limit build CPU usage across Seerr releases, whose Next.js config filename
    # has changed over time.
    next_config=""
    for candidate in "$HOME/seerr/next.config.mjs" "$HOME/seerr/next.config.ts" "$HOME/seerr/next.config.js"; do
        if [[ -f "$candidate" ]]; then
            next_config="$candidate"
            break
        fi
    done
    if [[ -n "$next_config" ]]; then
        if grep -Eq 'cpus:[[:space:]]*[0-9]+' "$next_config"; then
            echo "Build CPU limit is already configured"
        elif grep -q 'largePageDataBytes:' "$next_config"; then
            sed -i '/largePageDataBytes:/a\    cpus: 6,' "$next_config"
        else
            echo "No supported build CPU setting found in $(basename "$next_config"); skipping CPU limit"
        fi
    else
        echo "No Next.js config found; skipping CPU limit"
    fi
    if ! (cd "$HOME/seerr" && pnpm build) >> "$log" 2>&1; then
        echo "Failed to build seerr sqlite"
        exit 1
    fi
    echo "Succesfully built"
}

function _port() {
    LOW_BOUND=$1
    UPPER_BOUND=$2
    comm -23 <(seq "${LOW_BOUND}" "${UPPER_BOUND}" | sort) <(ss -Htan | awk '{print $4}' | cut -d':' -f2 | sort -u) | shuf | head -n 1
}

function _service() {
    local port
    mkdir -p "/home/$user/.config/systemd/user/"
    mkdir -p "/home/$user/.install/"
    mkdir -p "/home/$user/.config/seerr/"
    # Adapted from https://aur.archlinux.org/cgit/aur.git/tree/overseerr.service?h=overseerr
    cat > $HOME/.config/systemd/user/seerr.service << EOF
[Unit]
Description=seerr Service
Wants=network-online.target
After=network-online.target
[Service]
EnvironmentFile=%h/seerr/env.conf
Environment=NODE_ENV=production
Type=exec
Restart=on-failure
WorkingDirectory=%h/seerr
ExecStart=$(which node) dist/index.js
StandardOutput=append:$HOME/.logs/seerr.log
StandardError=append:$HOME/.logs/seerr.log
[Install]
WantedBy=default.target
EOF
    if [[ -f "$HOME/seerr/env.conf" ]]; then
        port=$(sed -n 's/^PORT=//p' "$HOME/seerr/env.conf" | head -n 1)
    fi
    if [[ -z "$port" ]]; then
        port=$(_port 1000 18000)
        if [[ -f "$HOME/seerr/env.conf" ]]; then
            printf '\nPORT=%s\n' "$port" >> "$HOME/seerr/env.conf"
        else
            cat > "$HOME/seerr/env.conf" << EOF
# specify on which port to listen
PORT=$port
EOF
        fi
    fi

    systemctl --user daemon-reload
    systemctl --user enable --now -q seerr
    touch $HOME/.install/.seerr.lock
    echo "Seerr is listening at http://$(hostname -f):$port"

}

function _upgrade() {
    if [[ ! -f "$HOME/.install/.seerr.lock" ]]; then
        echo "Seerr is not installed."
        return
    fi

    echo "Stopping Seerr for upgrade"
    systemctl --user stop seerr
    _deps
    _seerr_install
    _service
    echo "Seerr has been upgraded to the latest version"
}

function _remove() {
    systemctl --user disable --now seerr
    sleep 2
    rm -rf $HOME/seerr
    rm -rf $HOME/.config/seerr
    rm -rf $HOME/.config/systemd/user/seerr.service
    rm -rf $HOME/.install/.seerr.lock
}

echo 'This is unsupported software. You will not get help with this, please answer `yes` if you understand and wish to proceed'
if [[ -z ${eula} ]]; then
    read -r eula
fi

if ! [[ $eula =~ yes ]]; then
  echo "You did not accept the above. Exiting..."
  exit 1
else
  echo "Proceeding with installation"
fi

echo "Welcome to the seerr installer..."
echo ""
echo "What do you like to do?"
echo ""
echo "install = Install seerr"
echo "upgrade = Upgrade seerr to latest version"
echo "uninstall = Completely removes seerr"
echo "exit = Exits Installer"
while true; do
    read -r -p "Enter it here: " choice
    case $choice in
        "install")
            clear
            _deps
            _seerr_install
            _service
            break
            ;;
        "upgrade")
            _upgrade
            break
            ;;
        "uninstall")
            _remove
            break
            ;;
        "exit")
            break
            ;;
        *)
            echo "Unknown Option."
            ;;
    esac
done
exit
