# Troubleshooting Lupa

Start with the symptom you see. Run network checks from the machine or container where the agent
actually runs. Use a local or staging application for the checks below.

## The process is missing from Connect

**What you see:** Your program isn't listed on the Connect screen.

**Why:** Lupa can only discover processes it can see. A remote machine needs a running host
agent, and the agent and application need to run as the same OS user. A process in another
container may be outside the agent's view. Python 3.12 and 3.13 programs can't be joined in place.

**Fix:** On the application machine, run `./lupa-agent/lupa agent` as the application user
after configuring it for the correct server. Return to Connect and select that machine.
For Python 3.12 or 3.13, or when the program and agent are in different containers, start the
program through `lupa run -- <your usual command>` with the launcher available in the same
environment. See [Trying Lupa](try-it.md#2-connect-your-application) and
[Programs in Docker containers](deploy.md#programs-in-docker-containers).

## The agent key is refused (HTTP 401)

**What you see:** The host agent reports `the server refused the agent key`, or a program says
`the server at ... does not accept this agent key`.

**Why:** The key the agent sent doesn't match the one configured on the server it reached.
The agent key is different from the initial web setup code and from a person's API token.

**Fix:** Confirm the server address and use its current agent key. Check for stale values in
`LUPA_SERVER` and `LUPA_AGENT_KEY`: they take precedence over saved login settings, and flags
on `lupa agent` override both. Refresh the saved login or configure the environment and restart
the **agent**. Don't paste keys into logs, screenshots, or issue reports.
See [People and tokens](deploy.md#2-people-and-tokens) and
[Connect the application's instances](deploy.md#3-connect-the-applications-instances).

## Connection refused or the connection times out

**What you see:** The agent reports `nothing answers at ...` or `Connection refused`, or retries
after a timeout.

**Why:** The agent's environment can't reach the configured address. The server may be stopped,
bound only to loopback, or behind a firewall. In a container, `127.0.0.1` points to that container,
not to the Lupa server elsewhere.

**Fix:** Check `curl --max-time 5 http://127.0.0.1:7400/health` on the server for the default
local setup. Then check `/health` at the configured server URL from the agent's environment.
If only the local check works, verify the host, port, and HTTP or HTTPS scheme. Use a reachable
server address, and permit the connection only on the intended private network or through the
configured TLS reverse proxy. Don't disable TLS verification or open the server to the public
internet to get a successful check. See
[Reaching the server from other machines](deploy.md#4-reaching-the-server-from-other-machines).

## Java is missing, or live attach fails on a JRE

**What you see:** `lupa: the agent needs a JDK (java was not found on the PATH)`, or
`java -version` works but the runtime doesn't list the `jdk.attach` module.

**Why:** Finding the `java` command doesn't guarantee the JVM has the tools needed to attach
to an already running program. A Java runtime-only image may omit them.

**Fix:** Run the host agent or local-discovery server with a full JDK 17 or newer. In the same
shell or service environment, check `java -version` and
`java --list-modules | grep '^jdk\.attach@'`. Then restart the affected Lupa process and retry
Connect. If startup instrumentation suits your setup instead, see
[Running the agent](../README.md#running-the-agent).

## A watch says that the method is running now

The JVM goes on running the old code in a call that has already started, so a watch cannot reach into it.
This matters for loops that never end: `main`, a queue consumer, the `run()` of a thread. The watch says
"the method ... is running now; the watch starts at its next call" and captures nothing until then.

Watch a line in a method that the loop calls: every call of that method is a new one. If the work is
written directly in the loop, moving it into a method of its own makes it possible to watch. Starting the
application again does not help when the loop begins as soon as its class is loaded.

Python is not affected. Virtual threads are not checked, so such a watch there only stays silent.
