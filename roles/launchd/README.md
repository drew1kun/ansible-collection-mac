# launchd

Provision one macOS plist per invocation. No launchctl operations.

Required: launchd_type (daemon, agent, user_agent), launchd_owner,
launchd_plist (mapping with Label). Optional: launchd_group (wheel),
launchd_mode (0644). For user_agent specify the user's group, typically staff.
System directories are assumed to exist on macOS. User home is resolved using
local directory services; network-only users are not supported.

```yaml
- ansible.builtin.include_role:
    name: launchd
  vars:
    launchd_type: daemon
    launchd_owner: root
    launchd_plist:
      Label: lan.cipherpunk.pf
      ProgramArguments:
        - /Library/Scripts/lan.cipherpunk.pf/firewall.sh
        - --domain=lan.cipherpunk
        - --check
      RunAtLoad: true
      StartInterval: 30
      StandardOutPath: /var/log/lan.cipherpunk.pf/firewall.log
      StandardErrorPath: /var/log/lan.cipherpunk.pf/firewall.log
```

Supports strings, booleans, integers, floats, arrays and dictionaries.
No null, binary data or date values. Quote YAML strings where needed.
Template validation uses plutil before replacing changed content; it does not
validate launchd semantics or run in check mode. Existing unchanged plists
are not revalidated. The role does not create log directories or executables.
