#!/bin/bash
user=$(whoami)
mkdir -p "$HOME/.logs/"
touch "$HOME/.logs/sonarr4k.log"
log="$HOME/.logs/sonarr4k.log"

function port() {
    LOW_BOUND=$1
    UPPER_BOUND=$2
    comm -23 <(seq ${LOW_BOUND} ${UPPER_BOUND} | sort) <(ss -Htan | awk '{print $4}' | cut -d':' -f2 | sort -u) | shuf | head -n 1
}

function _systemd() {
    cat > $HOME/.config/systemd/user/sonarr4k.service << SERVICE
[Unit]
Description=Sonarr 4K instance
After=syslog.target network.target

[Service]
Type=simple
Environment="TMPDIR=%h/.tmp"
ExecStart=%h/Sonarr4k/Sonarr -nobrowser -data=%h/.config/Sonarr4k
WorkingDirectory=%h
Restart=on-failure

[Install]
WantedBy=default.target
SERVICE

}

function _download() {
    echo "Downloading Sonarr 4K binaries"
    wget "https://services.sonarr.tv/v1/download/main/latest?version=4&os=linux&arch=x64" -q  --show-progress -O $HOME/sonarr4k.tar.gz 

    echo "Extracting Sonarr 4K binaries"
    mkdir -p $HOME/Sonarr4k
    tar -C $HOME/Sonarr4k -xzf $HOME/sonarr4k.tar.gz --strip=1 >> "$log" 2>&1
    rm $HOME/sonarr4k.tar.gz
}

function _install() {
    _download

    port=$(port 8000 11000)
    _systemd

    mkdir -p "$HOME/.config/systemd/user/"
    mkdir -p "$HOME/.config/Sonarr4k/"
    
    echo "Installing the service"
    api_key=$(openssl rand -hex 16)
    cat > $HOME/.config/Sonarr4k/config.xml << EOF

<Config>
  <LogLevel>info</LogLevel>
  <EnableSsl>False</EnableSsl>
  <Port>${port}</Port>
  <SslPort>9898</SslPort>
  <UrlBase></UrlBase>
  <BindAddress>*</BindAddress>
  <AuthenticationMethod>None</AuthenticationMethod>
  <UpdateMechanism>BuiltIn</UpdateMechanism>
  <Branch>main</Branch>
  <LaunchBrowser>False</LaunchBrowser>
  <SslCertHash></SslCertHash>
  <ApiKey>${api_key}</ApiKey>
</Config>
EOF
    systemctl enable --user --now -q sonarr4k
    mkdir -p "$HOME/.install/"
    touch "$HOME/.install/.sonarr4k.lock"

    echo "Attempting to contact Sonarr 4K API"
    if ! timeout 45 bash -c -- "while ! curl -fL \"http://127.0.0.1:${port}/api/v3/system/status?apiKey=${api_key}\" >> \"$log\" 2>&1; do sleep 5; done"; then
        echo "Sonarr 4K API did not respond as expected. Installation failed."
        exit 1
    fi
    
    read -rep "Please set a password for your Sonarr 4K user '${user}': " -i "" password
    echo "Applying authentication"
    payload=$(curl -sL "http://127.0.0.1:${port}/api/v3/config/host?apikey=${api_key}" | jq ".authenticationMethod = \"forms\" | .username = \"${user}\" | .password = \"${password}\" | .passwordConfirmation = \"${password}\"")
    curl -s -v "http://127.0.0.1:${port}/api/v3/config/host?apikey=${api_key}" -X PUT --header 'Content-Type: application/json' --data-raw "${payload}" >> "$log" 2>&1
    sleep 15
    systemctl restart --user sonarr4k
    echo "Now up and running at http://$(hostname -f):${port}"
}

function _remove {
    systemctl stop --user sonarr4k
    systemctl disable --user sonarr4k >> "$log" 2>&1
    rm -rf $HOME/.config/Sonarr4k >> "$log" 2>&1
    rm $HOME/.config/systemd/user/sonarr4k.service >> "$log" 2>&1
    rm "$HOME/.install/.sonarr4k.lock" >> "$log" 2>&1
    rm -rf $HOME/Sonarr4k >> "$log" 2>&1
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

echo "Welcome to The Sonarr 4K installer..."
echo ""
echo "What do you like to do?"
echo "install = Install Sonarr 4K"
echo "uninstall = Completely removes Sonarr 4K"
echo "upgrade = Upgrade Sonarr 4K to latest version"
echo "exit = Exits Installer"
while true; do
    read -r -p "Enter it here: " choice
    case $choice in
        "install")
            if [[ -f "$HOME/.install/.sonarr4k.lock" ]]; then
                echo "Sonarr 4K is already installed."
            else
                _install
            fi
            break
            ;;
        "upgrade")
            if [[ -f "$HOME/.install/.sonarr4k.lock" ]]; then
                systemctl --user stop sonarr4k
                _systemd
                _download
                systemctl --user daemon-reload
                systemctl --user start sonarr4k
                echo "Sonarr 4K has been upgraded to the latest version"
            else
                echo "Sonarr 4K is not installed"
            fi
            break
            ;;
        "uninstall")
            if [[ ! -f "$HOME/.install/.sonarr4k.lock" ]]; then
                echo "Sonarr 4K is not installed."
                break
            else
                _remove
                echo "Sonarr 4K has been uninstalled."
            fi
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
