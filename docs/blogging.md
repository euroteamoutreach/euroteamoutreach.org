# Writing and publishing a blog post

The whole path from a blank draft to a live post and its email, for when it has been a while.

## The short version

1. `hugo new content blog/YYYY-MM-DD-my-post.md`. The file name's date is the publish date and its full name is the URL.
2. Fill in the front matter (`author`, `description`, `tags`, `cover`, `caption`) and write the post.
3. Upload its photos with `scripts/upload-blog-images.rb` and a manifest in `scripts/blog-images/`.
4. Preview with `hugo server -D`.
5. Set `draft: false`, open a PR, and check the deploy preview.
6. Merge. A post dated today or earlier goes live with that deploy. A post dated in the future goes live on its date by itself. Either way, MailChimp emails it at its next daily check (9:00 Central).

The rest of this page is the detail behind each step.

## 1. Create the draft

```bash
hugo new content blog/2027-03-15-spring-update.md
```

The archetype (`archetypes/blog.md`) reads the file name:

- **URL:** the whole name becomes the slug, so this post lives at `/blog/2027-03-15-spring-update/`.
- **Date:** the leading `YYYY-MM-DD` becomes `date`, so the date in the URL and on the page agree.
- **Title:** the rest of the name, title-cased ("Spring Update"). Edit it freely; it doesn't affect the URL.

To move a post to another day, rename the file and change both `slug` and `date` to match. Once a post is live, don't change its URL.

## 2. Front matter

| Field         | What to put                                                                                                                                                                                                                                                                                            |
| ------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `title`       | The headline.                                                                                                                                                                                                                                                                                          |
| `date`        | Date only, quoted: `"2027-03-15"`. It is the publish date (see step 6). Never add a time.                                                                                                                                                                                                              |
| `author`      | A plain name, e.g. `Joshua Steele`. Leave empty to show none.                                                                                                                                                                                                                                          |
| `draft`       | `true` while writing. **Set `false` before merging**, or the post never publishes.                                                                                                                                                                                                                     |
| `description` | **The email excerpt.** MailChimp emails the cover, then this text, then a "Read more" button, and it is also the post's card text on `/blog/` and its link-preview text. Write a paragraph a subscriber would want to read, usually the post's opening paragraph. Plain text: Markdown isn't rendered. |
| `tags`        | One or more from the fixed list: `bible-first` · `cmo` · `good-and-evil` · `team` · `ugo` · `war`. Spelled as on ofreport. Every post is about Ukraine, so there is no `ukraine` tag. Add a new tag only on purpose.                                                                                   |
| `cover`       | A Cloudinary public ID, e.g. `blog/2027/spring-update/cover`. Shown on the post, its card, and in the email.                                                                                                                                                                                           |
| `caption`     | Optional caption under the cover.                                                                                                                                                                                                                                                                      |
| `slug`        | Set by the archetype from the file name. Leave it.                                                                                                                                                                                                                                                     |
| `aliases`     | Leave empty. It holds legacy URLs for the migrated posts.                                                                                                                                                                                                                                              |

House style applies to posts too: "Lviv", lowercase "russia", KJV for Scripture, capitalised pronouns for God (see `CLAUDE.md` "Copy & Style Conventions").

## 3. Photos

Photos live in ETO's Cloudinary account under `blog/YYYY/<post>/`. Upload them with the script rather than the Cloudinary console: the console adds a random suffix to every ID (`IMG_4322_ke0gf4`), while the script uses the IDs you choose, so you can write the post before uploading.

1. **List them** in `scripts/blog-images/<post>.tsv`, one per line, tab-separated: the word `image`, the public ID (descriptive name), and the source (a local file path or a URL). `scripts/blog-images/2026-12-04-ugo-2026-report.tsv` is a worked example.
2. **Upload:**

   ```bash
   op run --env-file <secrets file> -- ruby scripts/upload-blog-images.rb --manifest scripts/blog-images/<post>.tsv
   ```

   Re-runs are safe; IDs that already exist are skipped.

3. **Verify:** the same command with `--verify` added (no credentials needed). Every ID must deliver.
4. **Commit the manifest with the post**, as the record of where each photo came from.

**Credentials.** The upload key is a standing Master Admin key in 1Password, used only for blog uploads. The secrets file lives outside the repo and holds only 1Password references, which `op run` resolves for that one command:

```bash
CLOUDINARY_API_KEY=op://<vault>/<item>/<field>
CLOUDINARY_API_SECRET=op://<vault>/<item>/<field>
```

If the file is gone, recreate it from the 1Password item. Never put the key itself in the repo.

**In the post body**, place a photo with the `figure` shortcode:

```markdown
{{< figure src="blog/2027/spring-update/team-photo" caption="The team in Lviv" width="4032" height="3024" >}}
```

`caption` doubles as alt text (or pass `alt`); the build fails if both are missing. `width` and `height` are the original's pixel size, which reserves space so the page doesn't jump while the photo loads.

## 4. Preview

- **Locally:** `hugo server -D` shows drafts and future-dated posts.
- **Deploy preview:** every PR gets one. It shows future-dated posts (`--buildFuture`) but **not drafts**, so set `draft: false` before relying on it.

To see the email, send a test from MailChimp (see step 7).

## 5. Merge

Open a PR with `draft: false`, let CI pass, look over the deploy preview, and squash-merge. What happens next depends only on the post's date.

## 6. How publishing works

Production builds leave out posts dated after the build, so a post appears only when a production build runs on or after its date.

### Dated today or earlier

Merging deploys `main` to Netlify, and that deploy publishes the post. Nothing else to do.

Dates count from midnight **UTC**. Just after midnight in Ukraine it is still the previous day in UTC, so a post dated "today" there waits for the first scheduled run after midnight UTC instead (below).

### Dated in the future

Merge it and you are done. On its date it goes live by itself:

1. **Merging switches the schedule on.** `.github/workflows/arm-scheduled-publish.yml` runs on every push to `main` that touches `content/blog/`. If a non-draft post is dated after today, it enables the Scheduled Publish workflow.
2. **Scheduled Publish checks every four hours** (00:23, 04:23, 08:23, 12:23, 16:23, 20:23 UTC). `scripts/posts-due.sh` looks for a post that is not a draft, is dated today or earlier, and is missing from the production sitemap. Only then does it call a Netlify build hook (repo secret `NETLIFY_BUILD_HOOK`) to rebuild production. Otherwise nothing builds.
3. **The first run on the post's date publishes it,** normally the 00:23 UTC run (evening of the day before in Central time). That is well before MailChimp's 9:00 Central check, so the email goes out the same day.
4. **The schedule switches itself off.** The next run finds the post live and nothing else scheduled, and disables Scheduled Publish. Between scheduled posts it makes no runs at all.

Because the check looks at the live sitemap rather than the calendar, each post builds once, and a late or skipped GitHub run is caught up by the next one. If a build fails, the post is still missing, the schedule stays on, and the next run tries again.

Several future posts at once work the same way: the schedule stays on until the last one is live.

**Whether the schedule is on lives in GitHub, not in the repo.** Check it with:

```bash
gh workflow list --all   # "Scheduled Publish  active" or "disabled_manually"
```

Off is the normal state when nothing is scheduled.

## 7. The email

MailChimp's **"ETO Blog"** RSS campaign reads `https://euroteamoutreach.org/feed.xml` once a day at **9:00 Central** and emails any post newer than its last send: cover, `description`, and a "Read more" button. Each post is emailed once.

- **Test before the date** from a _replicated_ copy of the campaign, sent to yourself, then delete the copy. The original has used up the free plan's 12 tests per email.
- **Mind dual subscribers.** Many readers also get ofreport.com's emails. If a post overlaps with an ofreport post, date it a couple of days apart (the UGO 2026 report went out two days after its ofreport counterpart for this reason).

## 8. Check it worked

After the post's date (and the 9:00 Central check, for the email):

- The post loads at `https://euroteamoutreach.org/blog/<slug>/` and shows on `/blog/`.
- It is in `https://euroteamoutreach.org/sitemap.xml` and `/feed.xml`.
- The email went out (MailChimp → Campaigns → "ETO Blog").

**If a future-dated post didn't appear:**

1. Is it `draft: false`, with a date-only `date` that matches the file name?
2. Is the schedule on (`gh workflow list --all`)? Did a recent Scheduled Publish run fail? Look in the repo's Actions tab.
3. Run the check by hand. GitHub won't run a turned-off workflow, so enable it first:

   ```bash
   gh workflow enable "Scheduled Publish" && gh workflow run "Scheduled Publish"
   ```

   If a post is due it builds; if nothing is due or scheduled, the run switches the schedule back off. Safe at any time.

4. To see what the check sees, run the script locally: `scripts/posts-due.sh` (due and missing from the live sitemap) or `scripts/posts-due.sh --scheduled` (dated after today). Set `TODAY=YYYY-MM-DD` to try another date.
