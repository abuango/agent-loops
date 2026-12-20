#!/usr/bin/env python3
# jobs.py give loop-2 12 "what to do" | next loop-2 | done loop-2 | list
import fcntl, json, os, pathlib, sys

command, *args = sys.argv[1:]
path = pathlib.Path(__file__).with_name("jobs.json")
path.touch()
with path.open("r+") as file:
    fcntl.flock(file, fcntl.LOCK_EX)  # the other loops wait here
    jobs = json.loads(file.read() or "[]")
    mine = [job for job in jobs if args and job["worker"] == args[0]]
    if command == "list":
        print(json.dumps(jobs))
    elif command == "next":
        print(mine[0]["issue"], mine[0]["text"]) if mine else sys.exit(1)
    elif command == "done" and mine:
        jobs.remove(mine[0])
    elif command == "give":
        worker, issue, text = args[0], int(args[1]), args[2]
        if worker not in os.environ["WORKERS"].split():
            sys.exit(f"There is no worker called {worker}")
        if any(job["issue"] == issue for job in jobs):
            sys.exit(f"Issue {issue} already has a worker")
        jobs.append({"worker": worker, "issue": issue, "text": text})
    file.seek(0)
    file.truncate()
    json.dump(jobs, file)
