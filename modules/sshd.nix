# Homebrew OpenSSH (10.6+) as the SSH server in place of macOS Remote Login,
# so ssh-mldsa44-ed25519 keys work. Reuses the macOS host keys so existing
# known_hosts entries stay valid, and adds an ML-DSA host key.
#
# Also listens on 2222 so it can be tested while Remote Login still holds 22.
# Cut over once 2222 works:
#   sudo launchctl bootout system/com.openssh.sshd
#   sudo launchctl disable system/com.openssh.sshd
#   sudo launchctl kickstart -k system/org.nixos.homebrew-sshd
{...}: {
  environment.etc."ssh/sshd_config_homebrew".text = ''
    Port 22
    Port 2222
    HostKey /etc/ssh/ssh_host_mldsa44_ed25519_key
    HostKey /etc/ssh/ssh_host_ed25519_key
    HostKey /etc/ssh/ssh_host_ecdsa_key
    HostKey /etc/ssh/ssh_host_rsa_key
    AuthorizedKeysFile .ssh/authorized_keys
    UsePAM yes
    AcceptEnv LANG LC_*
    Subsystem sftp /opt/homebrew/opt/openssh/libexec/sftp-server
  '';

  system.activationScripts.postActivation.text = ''
    if [ ! -f /etc/ssh/ssh_host_mldsa44_ed25519_key ]; then
      /opt/homebrew/bin/ssh-keygen -q -t mldsa44-ed25519 -N "" -f /etc/ssh/ssh_host_mldsa44_ed25519_key
    fi
  '';

  launchd.daemons.homebrew-sshd.serviceConfig = {
    ProgramArguments = ["/opt/homebrew/sbin/sshd" "-D" "-f" "/etc/ssh/sshd_config_homebrew"];
    RunAtLoad = true;
    KeepAlive = true;
  };
}
