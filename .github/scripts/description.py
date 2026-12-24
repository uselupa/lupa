"""Holds a pull request until three things are there. Run by .github/workflows/cicd.yml
of every Lupa repository.

  description.py OWNER/REPO [--dry-run]

1. The author starred uselupa/lupa.
2. The description says how the change was tested.
3. The author wrote on the issue the pull request closes or names with "Refs uselupa/lupa#1", so others see it is taken. GitHub only lets us assign
   people who did that, and this assigns them when the issue is in the same repository.

Until then the pull request has the label "needs info", and the required status "ready for review" keeps the merge
button closed. Every open pull request gets that status, because a missing one also blocks. It only reads text: it never checks out or runs anything
from a pull request.

It also keeps pull requests moving that wait for their author: a reminder after one day, a second one two days later,
and after seven days the pull request is closed and its issue is free again. Anything the author does (a comment, a
commit, an edit of the description) starts the days anew. A draft, a pull request with the label "on hold" and one that
waits for a maintainer are left alone."""
import datetime, json, os, re, sys, urllib.error, urllib.request

LABEL = "needs info"
STATUS = "ready for review"  # required by the rules of the main branch
MARK = "<!-- lupa-needs-info -->"
CREATOR = "ihakhverdiyev-dev"  # GitHub tells a workflow "contributor" instead of "member" when the membership is private
SLACK = "https://join.slack.com/t/uselupa/shared_invite/zt-4kc141ph1-OQWnCgz~rBDsYgsae9HKsw"
STAR = 'First, star the project: https://github.com/uselupa/lupa. Lupa is free and open source, and stars are how other people find it.'
TEST = 'Fill in "How was it tested?" in the description: the commands you ran and what you saw.'
ISSUE = 'Leave a short comment on {}, for example "I\'m on it", so others see it is taken and we can assign you.'

WAITING = "<!-- lupa-waiting -->"
HOLD, NO_ANSWER = "on hold", "no answer"
# How long after the author was asked, and after each reminder, the next step comes: day 1, day 3, day 7.
STEPS = [datetime.timedelta(days=1), datetime.timedelta(days=2), datetime.timedelta(days=4)]


SHORT = {STAR: "star", TEST: "test result", ISSUE: "comment on the issue"}


def message(login, missing, first):
    lines = [MARK, f"Hi @{login}, {'welcome to Lupa and thank you for your first pull request!' if first else 'thank you for the pull request!'}"]
    if not missing:
        lines += ["", "Everything is here. A maintainer looks at it next."]
    if missing:
        lines += ["", "Before we can merge it, please:", "", *(f"- {item}" for item in missing),
                  "", "**When you are finished, write \"done\" in a comment on this pull request.** I check again within a minute or two and update this list. The merge button stays closed until everything is here."]
    lines += ["", f"You are also invited to our Slack, where contributors ask questions and talk about what comes next: [join the Lupa community]({SLACK})."]
    return "\n".join(lines)


def named(body):
    """The numbers of the uselupa/lupa issues named like "Refs uselupa/lupa#65". GitHub does not count "Refs" as a link, so they are not in its own list."""
    text = re.sub(r"<!--.*?-->", "", body or "", flags=re.S)
    return sorted({int(n) for n in re.findall(r"(?i)\b(?:refs?|references?|part of):?\s+(?:uselupa/lupa#|https://github\.com/uselupa/lupa/issues/)(\d+)", text)})


def tested(body):
    """Does the description say how the change was tested?"""
    text = re.sub(r"<!--.*?-->", "", body or "", flags=re.S)
    text = "\n".join(line for line in text.splitlines() if not re.match(r"\s*[-*] \[[ xX]\]", line))
    parts = re.split(r"(?m)^#{1,6}\s+(.*)$", text)
    for heading, content in zip(parts[1::2], parts[2::2]):
        if re.search(r"(?i)\btest|verif", heading):
            if len(re.sub(r"\W", "", content)) >= 15:
                return True
    # Written without the template: a part that starts with "Validation:" or "Testing:" and says something.
    part = re.search(r"(?im)^\W*(?:validation|testing|tests|tested|verification)\b\W*", text)
    if part and len(re.sub(r"\W", "", text[part.end():])) >= 40:
        return True
    # Written without the template: a command, its output or a picture next to a word about testing.
    if not re.search(r"(?i)\b(tested|tests?|verified|verif\w+|ran|checked|output|screenshots?)\b", text):
        return False
    return bool(re.search(r"```|!\[|<img", text)
                or re.search(r"(?im)^.*\b(tested|verified|ran|checked)\b.*`[^`]+`.*$", text))


def api(path, data=None, method=None):
    request = urllib.request.Request("https://api.github.com/" + path, method=method,
                                     data=None if data is None else json.dumps(data).encode(),
                                     headers={"Accept": "application/vnd.github+json", "Authorization": "Bearer " + os.environ["GITHUB_TOKEN"]})
    with urllib.request.urlopen(request, timeout=30) as answer:
        return json.loads(answer.read() or "null")


def add_label(repo, number, name, color, description):
    try:
        api(f"repos/{repo}/labels", {"name": name, "color": color, "description": description})
    except urllib.error.HTTPError as problem:
        if problem.code != 422:  # 422: the label is already there
            raise
    api(f"repos/{repo}/issues/{number}/labels", {"labels": [name]})


def main(repo, dry):
    owner, name = repo.split("/")
    answer = api("graphql", {"query": """query($owner:String!,$name:String!){repository(owner:$owner,name:$name){
pullRequests(states:OPEN,first:100){nodes{number headRefOid commits(last:1){nodes{commit{status{contexts{context state description}}}}} body isDraft createdAt authorAssociation author{login __typename}
labels(first:20){nodes{name}} assignees{totalCount} closingIssuesReferences(first:5){nodes{number state repository{nameWithOwner}
author{login} assignees(first:10){nodes{login}} comments(last:100){nodes{author{login}}}}}}}}}""", "variables": {"owner": owner, "name": name}})
    if answer.get("errors"):
        raise SystemExit("::error::" + "; ".join(problem["message"] for problem in answer["errors"]))
    seen, stars = set(), {}

    def starred(login):
        """Looks in the public list of the person, newest first: the token of a workflow may not read who starred a project."""
        if login not in stars:
            stars[login] = False
            for page in range(1, 11):
                projects = api(f"users/{login}/starred?per_page=100&page={page}")
                if any(project["full_name"] == "uselupa/lupa" for project in projects):
                    stars[login] = True
                if stars[login] or len(projects) < 100:
                    break
        return stars[login]

    def issue_named(number):
        """The same shape as GitHub's own list of linked issues; None when there is no such issue."""
        place = f"repos/uselupa/lupa/issues/{number}"
        try:
            one = api(place)
            if "pull_request" in one:
                return None
            wrote = api(place + "/comments?per_page=100")
        except urllib.error.HTTPError as problem:
            if problem.code in (404, 410):
                return None
            raise
        return {"number": number, "state": one["state"].upper(), "repository": {"nameWithOwner": "uselupa/lupa"}, "author": one["user"],
                "assignees": {"nodes": one["assignees"]}, "comments": {"nodes": [{"author": c["user"]} for c in wrote]}}

    def merged_before(login):
        return api(f"search/issues?q=is:pr+is:merged+org:uselupa+author:{login}&per_page=1")["total_count"] > 0

    def status(pr, ready, text):
        now = (pr["commits"]["nodes"][0]["commit"]["status"] or {"contexts": []})["contexts"]
        state = "success" if ready else "failure"
        if (state.upper(), text) not in [(one["state"], one["description"]) for one in now if one["context"] == STATUS]:
            print(f"#{pr['number']}: {STATUS}: {state}, {text}")
            if not dry:
                api(f"repos/{repo}/statuses/{pr['headRefOid']}", {"state": state, "context": STATUS, "description": text})

    for pr in sorted(answer["data"]["repository"]["pullRequests"]["nodes"], key=lambda one: one["number"]):
        author = pr["author"]
        if not author or author["__typename"] != "User" or pr["authorAssociation"] in ("OWNER", "MEMBER") or author["login"] == CREATOR:
            status(pr, True, "Nothing is missing")
            continue
        login, number, path = author["login"], pr["number"], f"repos/{repo}/issues/{pr['number']}"
        if not pr["assignees"]["totalCount"]:
            print(f"assign #{number} to its author {login}")
            if not dry:
                api(path + "/assignees", {"assignees": [login]})
        first = login not in seen and pr["authorAssociation"] in ("NONE", "FIRST_TIMER", "FIRST_TIME_CONTRIBUTOR") and not merged_before(login)
        seen.add(login)
        missing = [] if starred(login) else [STAR]
        if not tested(pr["body"]):
            missing.append(TEST)
        silent = []
        linked = pr["closingIssuesReferences"]["nodes"]
        for wanted in named(pr["body"]):
            if not any(one["number"] == wanted and one["repository"]["nameWithOwner"] == "uselupa/lupa" for one in linked):
                linked = linked + [one for one in [issue_named(wanted)] if one]
        for issue in linked:
            where = issue["repository"]["nameWithOwner"]
            assigned = [person["login"] for person in issue["assignees"]["nodes"]]
            wrote = login in [c["author"]["login"] for c in issue["comments"]["nodes"] if c["author"]] + [(issue["author"] or {}).get("login")]
            if issue["state"] != "OPEN" or login in assigned:
                continue
            if not wrote:
                silent.append(f"{where}#{issue['number']}")
            elif where == repo and not assigned:
                print(f"assign #{issue['number']} to {login}")
                if not dry:
                    api(f"repos/{repo}/issues/{issue['number']}/assignees", {"assignees": [login]})
        names = [SHORT[item] for item in missing] + ([SHORT[ISSUE]] if silent else [])
        if silent:
            missing.append(ISSUE.format(" and ".join(silent)))
        if pr["isDraft"]:
            if dry:
                print(f"#{number} is a draft and left alone; missing: {missing}")
            status(pr, True, "Nothing is missing")
            continue
        status(pr, not missing, "Missing: " + ", ".join(names) + ". Then comment \"done\" here" if missing else "Nothing is missing")
        labelled = LABEL in [label["name"] for label in pr["labels"]["nodes"]]
        if missing and not labelled:
            print(f"#{number}: needs info: {missing}")
            if not dry:
                add_label(repo, number, LABEL, "D9A514", "Waiting for the author: see the comment in the pull request")
        if labelled and not missing:
            print(f"#{number}: complete")
            if not dry:
                api(f"{path}/labels/{LABEL.replace(' ', '%20')}", method="DELETE")
        if dry:
            continue
        talk = api(path + "/comments?per_page=100")
        if missing and talk and talk[-1]["user"]["type"] != "Bot" and re.match(r"\W*done\b", talk[-1]["body"] or "", re.I):
            print(f"#{number}: answer \"done\"")  # once: after this the last comment is ours
            api(path + "/comments", {"body": f"Thanks, I checked again. Still missing from @{login}:\n\n" + "\n".join(f"- {item}" for item in missing)})
        mine = [c for c in talk if MARK in (c["body"] or "") and c["user"]["type"] == "Bot"]
        if not mine and (missing or first):
            api(path + "/comments", {"body": message(login, missing, first)})
        elif mine and mine[0]["body"].strip() != message(login, missing, "welcome to Lupa" in mine[0]["body"]).strip():
            api(f"repos/{repo}/issues/comments/{mine[0]['id']}", {"body": message(login, missing, "welcome to Lupa" in mine[0]["body"])}, method="PATCH")


def moment(text):
    return datetime.datetime.fromisoformat(text.replace("Z", "+00:00"))


def asked(pr):
    """Since when the pull request waits for its author, and the address of the newest comment that says what. None when it waits for us."""
    login, labels = pr["author"]["login"], [label["name"] for label in pr["labels"]["nodes"]]
    if pr["isDraft"] or HOLD in labels:
        return None
    talk = [(moment(c["createdAt"]), c) for c in pr["comments"]["nodes"]]
    talk += [(moment(c["createdAt"]), c) for c in pr["reviews"]["nodes"]]
    talk += [(moment(c["createdAt"]), c) for thread in pr["reviewThreads"]["nodes"] for c in thread["comments"]["nodes"]]
    talk.sort(key=lambda one: one[0])
    done = [moment(pr["createdAt"])] + [when for when, c in talk if c["author"] and c["author"]["login"] == login]
    done += [moment(pr["lastEditedAt"])] if pr["lastEditedAt"] else []
    done += [moment(one["commit"]["committedDate"]) for one in pr["commits"]["nodes"]]
    done += [moment(one["createdAt"]) for one in pr["timelineItems"]["nodes"] if one]
    active = max(done)
    ours = [(when, c) for when, c in talk if when > active and c["author"] and c["author"]["__typename"] == "User"
            and (c["authorAssociation"] in ("OWNER", "MEMBER") or c["author"]["login"] == CREATOR)]
    if ours and ours[-1][1].get("state") == "APPROVED":
        return None
    found = [(when, c["url"]) for when, c in ours]
    if LABEL in labels:
        found += [(max(active, when), c["url"]) for when, c in talk if MARK in c["body"]][:1]
    return (min(when for when, _ in found), max(found)[1]) if found else None


def step(pr, now):
    """What is due: 0 the first reminder, 1 the second one, 2 closing. None when nothing is."""
    wait = asked(pr)
    if not wait:
        return None
    sent = sorted(moment(c["createdAt"]) for c in pr["comments"]["nodes"]
                  if WAITING in c["body"] and c["author"] and c["author"]["__typename"] == "Bot" and moment(c["createdAt"]) > wait[0])
    number = min(len(sent), 2)
    return number if now - (sent[-1] if sent else wait[0]) >= STEPS[number] else None


def reminder(login, number, address, now):
    day = now + STEPS[2] + (STEPS[1] if number == 0 else datetime.timedelta())
    return "\n".join([WAITING, f"@{login}, {'a short reminder' if number == 0 else 'a second reminder'}: this pull request is waiting for you. What is left is in [this comment]({address}).",
                      "", "No time right now, or stuck on something? Just say so here. Any comment or commit from you starts the days anew, and we are glad to help.",
                      "", f"Without an answer I close it on {day.day} {day:%B}, so that somebody else can take the issue."
                      + (" I will remind you once more before that." if number == 0 else "")])


def goodbye(login):
    return "\n".join([WAITING, f"@{login}, I am closing this because it has waited for an answer for a week, and the issue is free for others again.",
                      "", "Your work is not lost. If you want to go on, write here and we open it again. Thank you for the time you put into it."])


def freed(repo, number, login):
    return "\n".join([f"<!-- lupa-free:{repo}#{number} -->", f"This one is free again: {repo}#{number} by @{login} had no answer for a week and is closed. It may be a good start for whoever goes on.",
                      "", "Want to take it? Write \"I'm on it\" here."])


def follow(repo, dry, now):
    owner, name = repo.split("/")
    answer = api("graphql", {"query": """query($owner:String!,$name:String!){repository(owner:$owner,name:$name){pullRequests(states:OPEN,first:50){nodes{
number isDraft createdAt lastEditedAt authorAssociation author{login __typename} labels(first:20){nodes{name}}
commits(last:1){nodes{commit{committedDate}}}
timelineItems(last:20,itemTypes:[HEAD_REF_FORCE_PUSHED_EVENT,REOPENED_EVENT,READY_FOR_REVIEW_EVENT]){nodes{
... on HeadRefForcePushedEvent{createdAt} ... on ReopenedEvent{createdAt} ... on ReadyForReviewEvent{createdAt}}}
comments(last:100){nodes{url body createdAt authorAssociation author{login __typename}}}
reviews(last:50){nodes{url body state createdAt authorAssociation author{login __typename}}}
reviewThreads(last:50){nodes{comments(last:20){nodes{url body createdAt authorAssociation author{login __typename}}}}}
closingIssuesReferences(first:5){nodes{number state repository{nameWithOwner} assignees(first:10){nodes{login}}}}}}}}""",
                             "variables": {"owner": owner, "name": name}})
    if answer.get("errors"):
        raise SystemExit("::error::" + "; ".join(problem["message"] for problem in answer["errors"]))
    for pr in answer["data"]["repository"]["pullRequests"]["nodes"]:
        author, number, path = pr["author"], pr["number"], f"repos/{repo}/issues/{pr['number']}"
        if not author or author["__typename"] != "User" or pr["authorAssociation"] in ("OWNER", "MEMBER") or author["login"] == CREATOR:
            continue
        login = author["login"]
        if NO_ANSWER in [label["name"] for label in pr["labels"]["nodes"]]:
            print(f"#{number}: open again")
            if not dry:
                api(f"{path}/labels/{NO_ANSWER.replace(' ', '%20')}", method="DELETE")
        due = step(pr, now)
        if due is None:
            wait = asked(pr)
            print(f"#{number}: " + (f"waits for {login} since {wait[0]:%d %B %H:%M}" if wait else "does not wait for its author"))
            continue
        print(f"#{number}: {['first reminder', 'second reminder', 'close'][due]} for {login}")
        if dry:
            continue
        if due < 2:
            api(path + "/comments", {"body": reminder(login, due, asked(pr)[1], now)})
            continue
        api(path + "/comments", {"body": goodbye(login)})
        add_label(repo, number, NO_ANSWER, "8A8F98", "Closed because the author did not answer for a week")
        api(f"repos/{repo}/pulls/{number}", {"state": "closed"}, method="PATCH")
        for issue in pr["closingIssuesReferences"]["nodes"]:
            # An issue of uselupa/lupa is freed there, by community.py: the token of this repository may not write to it.
            if issue["state"] == "OPEN" and issue["repository"]["nameWithOwner"] == repo and repo != "uselupa/lupa":
                place = f"repos/{repo}/issues/{issue['number']}"
                if login in [person["login"] for person in issue["assignees"]["nodes"]]:
                    api(place + "/assignees", {"assignees": [login]}, method="DELETE")
                api(place + "/comments", {"body": freed(repo, number, login)})


if __name__ == "__main__":
    main(sys.argv[1], "--dry-run" in sys.argv)
    follow(sys.argv[1], "--dry-run" in sys.argv, datetime.datetime.now(datetime.timezone.utc))
