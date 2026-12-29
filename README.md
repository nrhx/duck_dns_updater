# Duck DNS Updater

PowerShell scripts that keep your [Duck DNS](https://www.duckdns.org/) domains pointing to your current public IP, using a Windows scheduled task.

```mermaid
flowchart LR
    T["Scheduled task<br/>every hour"] --> U["update_duck_dns.ps1"]
    C["Parameters, environment<br/>variables or config.json"] --> U
    U -->|HTTPS request| D["Duck DNS"]
    D -->|OK or KO| U
    U --> L["output.txt"]
```

> [!NOTE]
> Unless you set a fixed IP, Duck DNS uses the public IP of the network the computer is connected to. On a laptop, the domain follows the laptop. To reach your home, run this on a machine that stays there.

## Features

- Updates one or more domains per run
- Retries for about 10 minutes when the network is not ready or Duck DNS returns a server error
- Detects updates rejected by Duck DNS and reports them as failures
- Reads credentials from parameters, environment variables or `config.json`
- Creates or updates the scheduled task with a single command
- Writes a timestamped log

## Files

| File | Purpose |
| --- | --- |
| `update_duck_dns.ps1` | Sends the update to Duck DNS |
| `create_scheduled_task.ps1` | Creates or updates the scheduled task without asking questions |
| `setup_scheduled_task.ps1` | Interactive alternative for creating the task |
| `config.json.example` | Template for `config.json` |
| `config.json` | Your credentials (you create it, ignored by Git) |
| `output.txt` | Log (created on the first run, ignored by Git) |

## Requirements

- Windows with Windows PowerShell 5.1 (included in Windows 10 and 11)
- A Duck DNS account, with a domain and its token
- Administrator rights, only to create or change the scheduled task

## Quick start

1. Clone or download the repository, and open PowerShell in its folder.

2. Create your configuration file, then edit it with your domain and token:

   ```powershell
   Copy-Item config.json.example config.json
   notepad config.json
   ```

3. Test it. This updates your domain:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\update_duck_dns.ps1
   ```

4. Create the scheduled task and accept the administrator prompt:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\create_scheduled_task.ps1 -ConfigPath .\config.json
   ```

The task contains the full path to the script. If you move the folder, repeat step 4.

## Configuration

| Setting | Parameter | Environment variable | `config.json` key |
| --- | --- | --- | --- |
| Domains, comma-separated | `-Domains` | `DUCKDNS_DOMAINS` | `domains` |
| Token | `-Token` | `DUCKDNS_TOKEN` | `token` |
| IP (optional) | `-IP` | `DUCKDNS_IP` | `ip` |

Each setting is resolved separately, and the first value found is used:

```mermaid
flowchart LR
    P["1. Parameter"] -->|not set| E["2. Environment variable"]
    E -->|not set| F["3. config.json"]
    F -->|domains or token missing| X["Error, exit code 1"]
```

Environment variables take priority over `config.json`, even when you use `-ConfigPath`.

### config.json

```json
{
  "domains": "subdomain1,subdomain2",
  "token": "your-duckdns-api-token",
  "ip": ""
}
```

The script looks for it in its own folder. Use `-ConfigPath` for another location:

```powershell
.\update_duck_dns.ps1 -ConfigPath "C:\path\to\config.json"
```

### Environment variables

To set them persistently for your user:

```powershell
[Environment]::SetEnvironmentVariable("DUCKDNS_DOMAINS", "your-subdomain", "User")
[Environment]::SetEnvironmentVariable("DUCKDNS_TOKEN", "your-token", "User")
```

Open a new console afterwards so that it picks them up.

### Parameters

```powershell
.\update_duck_dns.ps1 -Domains "subdomain1,subdomain2" -Token "your-token"
.\update_duck_dns.ps1 -Domains "subdomain" -Token "your-token" -IP "203.0.113.42"
```

## How an update works

```mermaid
flowchart TD
    A["Start"] --> B["Read domains, token and IP"]
    B --> C["Send request to Duck DNS"]
    C --> D{"Result?"}
    D -->|OK| E["Log success<br/>exit code 0"]
    D -->|KO| F["Log rejection<br/>exit code 1"]
    D -->|"Network error, server error<br/>or unexpected response"| G{"Time left to retry?<br/>(10 minutes in total)"}
    G -->|Yes| H["Wait 30 seconds"]
    H --> C
    G -->|No| I["Log error<br/>exit code 1"]
```

`KO` is not retried, because it means that the domain or the token is wrong.

The retry limits are `$RetryTimeoutMinutes` and `$RetryDelaySeconds`, near the top of `update_duck_dns.ps1`.

## Scheduled task

`create_scheduled_task.ps1` creates the task, or updates it if it already exists:

```powershell
.\create_scheduled_task.ps1                              # every hour
.\create_scheduled_task.ps1 -IntervalMinutes 30          # every 30 minutes
.\create_scheduled_task.ps1 -ConfigPath .\config.json    # use this config file
.\create_scheduled_task.ps1 -WhatIf                      # preview, changes nothing
```

| Parameter | Default | Description |
| --- | --- | --- |
| `-TaskName` | `DuckDnsUpdater` | Name of the task |
| `-IntervalMinutes` | `60` | Minutes between runs, from 5 to 1440 |
| `-ConfigPath` | | Configuration file the task will use |
| `-UserId` | Current user | Account that runs the task |

It decides where the task gets its credentials in this order:

```mermaid
flowchart TD
    A{"-ConfigPath given?"} -->|Yes| B["Use that file"]
    A -->|No| C{"Task already runs<br/>this script?"}
    C -->|Yes| D["Keep its current arguments"]
    C -->|No| E{"Domain and token in persistent<br/>environment variables?"}
    E -->|Yes| F["Use the variables"]
    E -->|No| G{"config.json in<br/>the script folder?"}
    G -->|Yes| H["Use config.json"]
    G -->|No| I["Stop with an error"]
```

The task:

- runs only while the user is signed in, without elevated rights
- also runs on battery
- runs as soon as possible after a missed start, for example when the computer was asleep
- is stopped if it takes longer than 30 minutes

To run it now, or to check its last result (`0` means success):

```powershell
Start-ScheduledTask -TaskName DuckDnsUpdater
Get-ScheduledTaskInfo -TaskName DuckDnsUpdater
```

To remove it, from an administrator console:

```powershell
Unregister-ScheduledTask -TaskName DuckDnsUpdater
```

### Interactive setup

`setup_scheduled_task.ps1` asks for the credentials method, the interval and the task name. Run it from an administrator console. If you choose "Script parameters", the token is stored in the task's arguments.

## Log

Each run adds lines to `output.txt`, in the script folder. The file is not rotated. This is a run that recovers after the computer wakes up without a network:

```text
[2026.01.15 08:00:03] [Info] Duck DNS Updater started
[2026.01.15 08:00:03] [Info] Configuration loaded from C:\Tools\duck_dns_updater\config.json
[2026.01.15 08:00:03] [Info] Sending update request for domain(s): your-subdomain
[2026.01.15 08:00:03] [Warning] Attempt failed, retrying in 30 seconds - The remote name could not be resolved: 'www.duckdns.org'
[2026.01.15 08:00:33] [Info] Sending update request for domain(s): your-subdomain
[2026.01.15 08:00:34] [Success] SUCCESS: Duck DNS updated. Response: OK
[2026.01.15 08:00:34] [Success] Duck DNS Updater completed successfully
```

The "Configuration loaded" line can appear up to three times per run, once for each setting read from the file.

## Troubleshooting

| Symptom | What to do |
| --- | --- |
| `Domains not provided` or `Token not provided` | Set the missing value using any of the [configuration](#configuration) methods |
| `Duck DNS rejected the update` | Check the domain and the token in your Duck DNS account |
| `Failed to update Duck DNS` | Every retry failed. Check the internet connection; the next scheduled run tries again |
| The domain points to the wrong IP | Check which network the computer is on, and that no fixed IP is set in `ip` or `DUCKDNS_IP` |
| Changes to `config.json` have no effect | Look for `DUCKDNS_*` environment variables, or `-Domains` and `-Token` in the task's arguments |
| `running scripts is disabled on this system` | Run the script with `powershell -ExecutionPolicy Bypass -File`, as in the quick start |
| `No credentials found` when creating the task | Create `config.json`, or set the environment variables persistently |

## Security

- The token is stored in plain text in `config.json`, in environment variables and in task arguments. Anyone who can read them can change your domains.
- `config.json` inherits the permissions of its folder. On a shared computer, restrict it to your account.
- Git ignores `config.json` and `output.txt`. Do not force them into a commit.
- If the token is exposed, generate a new one in your Duck DNS account and update your configuration.

## License

Free to use and modify.
