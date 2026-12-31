# The dedicated server

The game's Linux export run headless in a container, one match to a container
(`Scripts/game/dedicated_server.gd`). How it is meant to work is in
`docs/dedicated-server-plan.md`, §10 and §11; this is how to run it.

| | |
|---|---|
| `Dockerfile`, `build.sh <tag>` | the image, from an export it makes |
| `smoke.sh <tag>` | plays a short match of bots in it |
| `release.py <tag> <version>` | pushes it to Edgegap and makes the version clients ask for |
| `test_release.py` | `python3 -m unittest discover -s server` |
| `fake_edgegap.mjs` | the backend function in front of a stand-in for Edgegap that runs the image here, or this checkout with no Docker |

## The whole chain on one machine

With Docker, Node 22 and a built image:

```bash
server/build.sh mitts-server:test
.claude/hooks/stage-net.sh server-ask
```

A party of two picks a standard game, the real function asks the stand-in for a
server, the image is started, both join it and come home, and it stops itself.

## Turning it on

Everything ships inert: until these are set, matches are hosted by players.

1. **Edgegap**: make an account, and in the dashboard copy the API token and the
   container registry's username and token.
2. **GitHub** (Settings → Secrets and variables → Actions):
   - `EDGEGAP_API_TOKEN`: the API token.
   - `EDGEGAP_REGISTRY_USERNAME`, `EDGEGAP_REGISTRY_TOKEN`: what Edgegap's
     machines pull the image with.
   - `SUPABASE_ACCESS_TOKEN`: a personal access token, from Supabase's
     Account → Access Tokens. It deploys the function and hands it Edgegap's.
3. Merge to `main`, or run the *Supabase* workflow there with `dry_run` off, to
   deploy the function.
4. Run *Deploy to Steam*. It releases the server of the same commit beside the
   client.

**To turn it off** without a client update, set the function's secret `HOSTED` to
`off` in the Supabase dashboard (Edge Functions → Secrets). `MAX_SERVERS` there
is how many matches may run at once (3 when unset); past it a match is hosted by
a player. It is what bounds the bill, because the key that calls the function
ships in every client.

A build from source has no server of its own and hosts its own matches. To try
one, start the game with `MITTS_SERVER_VERSION=0.1.<n>` set to a released version
whose protocol is the same.
