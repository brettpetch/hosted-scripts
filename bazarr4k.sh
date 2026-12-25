#!/bin/bash
mkdir -p "$HOME/.logs/"
touch "$HOME/.logs/bazarr4k.log"
log="$HOME/.logs/bazarr4k.log"

function _systemd() {
    cat > $HOME/.config/systemd/user/bazarr4k.service << SERVICE
[Unit]
Description=Bazarr 4K Instance
After=syslog.target network.target

[Service]
Type=simple
Environment="TMPDIR=%h/.tmp"
ExecStart=%h/Bazarr4k/python/bin/python bazarr.py -c=%h/.config/Bazarr4k
WorkingDirectory=%h/Bazarr4k
Restart=on-failure
KillSignal=SIGINT
SyslogIdentifier=bazarr

[Install]
WantedBy=default.target
SERVICE
}

function _download() {
    echo "Downloading Bazarr 4K binaries"
    wget "https://github.com/morpheus65535/bazarr/releases/latest/download/bazarr.zip" --show-progress -O "$HOME/bazarr4k.zip" 2>&1 | tee -a "$log"
    echo "Bazarr 4K download complete"

    echo "Extracting Bazarr 4K binaries"
    unzip -oq "$HOME/bazarr4k.zip" -d "$HOME/Bazarr4k" >> "$log" 2>&1
    echo "Bazarr 4K extraction complete"
    rm "$HOME/bazarr4k.zip" >> "$log" 2>&1

    echo "Downloading Python 3.13 binaries"
    wget "https://github.com/astral-sh/python-build-standalone/releases/download/20260924/cpython-3.13.15+20260924-x86_64-unknown-linux-gnu-install_only.tar.gz" --show-progress -O "$HOME/python.tar.gz" 2>&1 | tee -a "$log"
    echo "Python 3.13 download complete"

    echo "Extracting Python 3.13 binaries"
    tar -xf "$HOME/python.tar.gz" -C "$HOME/Bazarr4k" >> "$log" 2>&1
    echo "Python 3.13 extraction complete"
    rm "$HOME/python.tar.gz" >> "$log" 2>&1
}

function _install() {
    _download
    _systemd

    mkdir -p "$HOME/.config/systemd/user/"
    mkdir -p "$HOME/.config/Bazarr4k/"
    
    echo "Installing the service"
    systemctl enable --user --now -q bazarr4k
    mkdir -p "$HOME/.install/"
    touch "$HOME/.install/.bazarr4k.lock"

    echo "Installation complete. Will after boot be reachable at http://$(hostname -f):6767. Do not forget to enable authentication in in Bazarr settings!"
}

function _remove {
    systemctl stop --user bazarr4k
    systemctl disable --user bazarr4k >> "$log" 2>&1
    rm -rf $HOME/.config/Bazarr4k >> "$log" 2>&1
    rm $HOME/.config/systemd/user/bazarr4k.service >> "$log" 2>&1
    rm "$HOME/.install/.bazarr4k.lock" >> "$log" 2>&1
    rm -rf $HOME/Bazarr4k >> "$log" 2>&1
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

echo "Welcome to The Bazarr 4K installer..."
echo ""
echo "What do you like to do?"
echo "install = Install Bazarr 4K"
echo "upgrade = Upgrade Bazarr 4K to latest version"
echo "uninstall = Completely removes Bazarr 4K"
echo "exit = Exits Installer"
while true; do
    read -r -p "Enter it here: " choice
    case $choice in
        "install")
            if [[ -f "$HOME/.install/.bazarr4k.lock" ]]; then
                echo "Bazarr 4K is already installed."
            else
                _install
            fi
            break
            ;;
        "upgrade")
            if [[ -f "$HOME/.install/.bazarr4k.lock" ]]; then
                systemctl --user stop bazarr4k
                _systemd
                _download
                systemctl --user daemon-reload
                systemctl --user start bazarr4k
                echo "Bazarr 4K has been upgraded to the latest version"
            else
                echo "Bazarr 4K is not installed."
            fi
            break
            ;;
        "uninstall")
            if [[ ! -f "$HOME/.install/.bazarr4k.lock" ]]; then
                echo "Bazarr 4K is not installed."
                break
            else
                _remove
                echo "Bazarr 4K has been uninstalled."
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
