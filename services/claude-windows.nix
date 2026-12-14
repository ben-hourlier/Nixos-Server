{ config, lib, pkgs, ... }:

# Claude session limits: a 5-hour window starts with the first message. Work starts
# around 8:00 and lunch is at 13:00, so on its own the day gets only two windows.
# A one-word Haiku message at 5:01, 10:01 and 15:01 opens a window at each of these
# times: 5-10 (used 8-10, and by the morning audit), 10-15, 15-20. The minute of
# margin makes sure the previous window has ended.
#
# Token: `claude setup-token` on a workstation (valid one year), stored in
# secrets/secret.yaml as claude-oauth. A failed ping leaves the unit failed, and
# health.json lists failed units: an expired token shows on the QuickShell icon.

let
  ping = pkgs.writeShellApplication {
    name = "claude-window-ping";
    runtimeInputs = [ pkgs.claude-code ];
    text = ''
      CLAUDE_CODE_OAUTH_TOKEN=$(cat "$CREDENTIALS_DIRECTORY/token")
      export CLAUDE_CODE_OAUTH_TOKEN
      claude -p ok --model haiku > /dev/null
    '';
  };
in
{
  nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "claude-code";

  sops.secrets.claude-oauth = {
    owner = "root";
    mode = "0400";
  };

  systemd.services.claude-window-ping = {
    description = "Open a Claude 5-hour window";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    # A network glitch: try again a minute later, five times at most.
    unitConfig = {
      StartLimitIntervalSec = 600;
      StartLimitBurst = 5;
    };
    serviceConfig = {
      Type = "oneshot";
      DynamicUser = true;
      StateDirectory = "claude-window-ping";
      Environment = "HOME=/var/lib/claude-window-ping";
      LoadCredential = "token:${config.sops.secrets.claude-oauth.path}";
      ExecStart = "${ping}/bin/claude-window-ping";
      Restart = "on-failure";
      RestartSec = 60;
      TimeoutStartSec = 120;
    };
  };

  systemd.timers.claude-window-ping = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-* 05,10,15:01:00";
      # Not Persistent: a late ping after the server was down would shift the windows.
      Persistent = false;
    };
  };
}
