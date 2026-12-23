"""Run from the Ubuntu repository root. Never print parameter values."""
import json
import subprocess
from tempfile import NamedTemporaryFile
from getpass import getpass
from pathlib import Path

PREFIX = "/cdebite/deploy/"
HOME = Path.home()


def aws(*args, profile="cdebite-dev"):
    cmd = ["aws", "--profile", profile, "--no-cli-pager"]
    if profile == "cdebite-dev":
        cmd.extend(["--region", "eu-north-1"])
    result = subprocess.run(cmd + list(args), text=True,
                            stdout=subprocess.PIPE, check=True)
    return json.loads(result.stdout)


def main():
    if aws("sts", "get-caller-identity", "--output", "json")["Account"] != "800437751234":
        raise SystemExit("Unexpected AWS destination account")

    source = aws("configure", "export-credentials", "--format", "process",
                 profile="cde-provider")
    if source.get("SessionToken") or source.get("Expiration"):
        raise SystemExit("Temporary source credentials need a refresh mechanism.")

    values = {
        "aws_source_credentials": (
            "[cde-provider]\n"
            f"aws_access_key_id={source['AccessKeyId']}\n"
            f"aws_secret_access_key={source['SecretAccessKey']}\n"
        ),
        "supabase_ca": (HOME / ".postgresql/supabase-ca.crt").read_text(),
    }
    for user in ("airflow", "dbt"):
        key = HOME / f".snowflake/keys/{user}.p8"
        password = getpass(f"{user} Snowflake key passphrase: ")
        if not password:
            raise SystemExit("Empty passphrase")
        subprocess.run(["openssl", "pkey", "-in", str(key), "-noout",
                        "-passin", "stdin"], input=password + "\n", text=True, check=True)
        values[user + "_key"] = key.read_text()
        values[user + "_passphrase"] = password

    if any(not v.strip() or len(v.encode()) > 4096 for v in values.values()):
        raise SystemExit("Empty or oversized Standard parameter")

    for name, value in values.items():
        request = dict(Name=PREFIX + name, Type="SecureString", Tier="Standard",
                       Value=value, Overwrite=True)
        with NamedTemporaryFile(mode="w", dir="/dev/shm", suffix=".json") as tmp:
            json.dump(request, tmp)
            tmp.flush()
            result = aws("ssm", "put-parameter", "--cli-input-json",
                         "file://" + tmp.name, "--output", "json")
        print(PREFIX + name, "version", result["Version"])


if __name__ == "__main__":
    main()
