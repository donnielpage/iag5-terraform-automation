#!/usr/bin/env python3
import argparse
import json
import os
import sys


def main():
    parser = argparse.ArgumentParser(description="Write Terraform state JSON to a file")
    parser.add_argument("--content", required=True, help="Terraform state JSON string")
    parser.add_argument("--file_path", required=True, help="Absolute path to write the state file")
    args = parser.parse_args()

    try:
        state = json.loads(args.content)
    except json.JSONDecodeError as e:
        print(json.dumps({"success": False, "error": f"Invalid JSON in content: {str(e)}"}))
        sys.exit(1)

    file_path = args.file_path

    try:
        directory = os.path.dirname(file_path)
        if directory:
            os.makedirs(directory, exist_ok=True)

        with open(file_path, "w") as f:
            json.dump(state, f, indent=2)

        bytes_written = os.path.getsize(file_path)
        print(json.dumps({"success": True, "file": file_path, "bytes_written": bytes_written}))

    except OSError as e:
        print(json.dumps({"success": False, "error": f"Failed to write file: {str(e)}"}))
        sys.exit(1)


if __name__ == "__main__":
    main()
