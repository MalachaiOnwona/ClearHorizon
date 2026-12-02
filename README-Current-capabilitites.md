ClearHorizon now works as a **personal early-warning tool for Peruvian government decisions**. You say what you depend on (a scholarship, a salary, a pension). It finds where that topic gets published, checks those sources on a schedule, and alerts you with next steps when something threatens your plan. Below is what it does today, read from the current code.

_Status as of 2026-11-19, branch `feature/main/clearhorizon_v1`. Live sources and limits change, so re-check before quoting._

## 0. Try it

```bash
jac install
echo 'ANTHROPIC_API_KEY=sk-ant-...' > .env      # optional: without it everything runs on the rules
jac run web                                      # http://localhost:8000 (Monitor, Watches, Alerts, Mobile)
```

- **Watches page:** type a concern, uncheck "draft by llm" to try the offline rules, click **Draft the watch**, review the form, then **Save and start watching**.
- **Monitor page:** pick *Replay 2026* (May 2026 → WARNING, 108 days before the Fall 2026 term) or *Live sources*, then **Run the walker**.

Command line (it keeps **its own graph**, separate from the web server's):

```bash
jac run cli -- watch add "I'm a teacher: alert me if Congress plans to reduce my salary" --no-llm
jac run cli -- watches                       # list watches and their ids
jac run cli -- watch pause|resume|rm <id>
jac run cli -- scan --as-of 2026-05-15       # replay
jac run cli -- scan --mode live --no-llm     # fetch El Peruano, gob.pe, Congreso, then analyze
jac run cli -- alerts                        # alerts with next steps
jac run cli -- reset [--live-docs]           # clear alerts and runs (watches stay)
python3 -I core/adapters.py                  # hit each live source directly
```

## 1. Client perspective: what a person can do

**Workflow A: create a watch** (Watches page)
1. Type a sentence like *"I'm a teacher: alert me if Congress plans to reduce my salary."*
2. The app turns it into a form you can edit:
   - title and kind (scholarship / salary / pension / benefit / program / regulation)
   - the official program or law name (*Ley de Reforma Magisterial*)
   - the responsible agency (MINEDU)
   - the key date and fiscal year
   - the Spanish keywords to search, the El Peruano query, extra related words
   - which gob.pe institutions to read
3. You review it, then click **Save and start watching**. Later you can Edit, Pause or Delete it.
4. You also fill in your own profile and plan ("My plan"), so alerts are judged against your situation.

**Workflow B: monitoring** (Monitor page, CLI or phone)
- **Automatic:** a scan every 6 hours against live sources:
  - El Peruano, the official gazette
  - gob.pe legal-norms pages for 15 institutions (PRONABEC, MINEDU, MINSA, ONP, MEF…)
  - Congreso's bills API
- **Manual:** "Run the walker," which shows each step on screen.
- **Replay mode:** re-runs Anthony's real 2026 story (the call that didn't open in the spring, then opened late with 20 places) to answer "would Anthony have known in time?"

**Workflow C: act on an alert** (Alerts page)
- Each alert has a risk level (WATCH / WARNING / CRITICAL), a plain summary, evidence, and links to the official documents.
- It comes with a checklist of next steps: a transparency request under Ley 27806, the relevant Congress committee, the Defensoría, and backup options. Check-offs sync across every open screen.

**Use cases it fits today**
| Who                         | Watch                                     | What would trigger an alert                        |
| --------------------------- | ----------------------------------------- | -------------------------------------------------- |
| Student                     | Beca Generación del Bicentenario 2026     | The call is suspended, has no funding, or gets cut |
| Teacher                     | Ley de Reforma Magisterial / salary scale | A bill or decree that freezes or reduces pay       |
| Family member               | Pensión 65 for a grandmother              | A change in eligibility or a cut in the program    |
| Health worker, farmer, NGO  | MINSA / EsSalud / MIDAGRI programs        | Restructuring, mergers, spending restrictions      |
| Journalist / advocacy group | Several watches at once                   | Early notice of decrees and bills to report on     |

**What a client would notice is missing**
- Alerts only appear in the app. There's no email, SMS or push notification yet, so you have to open it.
- It's single-person, with no login.
- It covers Peru only and searches in Spanish only.

## 2. What needs an AI model and what a coder can build

**Nothing in the app strictly requires the AI model.** It runs fully without one, which you saw in the test above. The model makes three things better.

| Capability                                               | Today without AI (plain code)                                                                                                                 | What the AI adds                                                                                                   | Could a coder replace the AI?                                                            |
| -------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------- |
| Fetching, de-duplication, 6-hour schedule, history       | ✅ All code                                                                                                                                   | —                                                                                                                  | Already code                                                                             |
| **Drafting a watch** from free text                      | A small catalog of concepts (scholarship, teachers, salaries, pensions, health…) plus phrase extraction                                       | Handles *any* topic, including ones outside the catalog, and picks the right institutions and official terms       | Partly: a bigger curated catalog covers common topics, but never the long tail           |
| Budget-cut detection                                     | ✅ Compares the program's budget by year: line missing → CRITICAL, cut of 30% or more → WARNING, smaller cut → WATCH                          | Explanation only. The model can never lower this rule's risk level                                                 | Already code                                                                             |
| **Threat detection in documents**                        | Keyword rules: the topic name plus a threat phrase ("suspende", "deroga", "sin financiamiento"… → WARNING; "modifica", "reorganiza"… → WATCH) | Reads the document and **confirms or dismisses** the keyword hit; this is the main protection against false alarms | Partly: a trained classifier on labeled decrees could work, but you'd need training data |
| **Explaining the impact** ("this means your 2026 call…") | Template text                                                                                                                                 | A personal, readable explanation tied to your plan and deadline                                                    | No, not well                                                                             |
| **Next steps**                                           | A Peru template (Ley 27806 request, the right committee, the Defensoría)                                                                      | Steps tailored to the actual document and date                                                                     | Mostly: templates for each kind of watch get you about 80% of the way                    |

So the AI is a **quality layer**. It understands open-ended topics, cuts false alarms and writes better explanations. Detection itself is rules a coder owns.

## 3. Engineer perspective: how it's built and how it scales

**Architecture:** one graph: Person → Watches (Topics) → Sources → Documents, plus Alerts → Next steps. Programs called walkers move through it, so a scan is literally a path you can watch. The web app, phone app, CLI and scheduler all call the same core.

**What blocks scaling today**
1. **One shared graph, every endpoint public.** It needs logins and one graph per user before more than one person can use it.
2. **One server worker with an in-memory event stream.** It can't run on several servers, and the live event history is lost on restart.
3. **One scan at a time,** enforced by a global lock.
4. **Scraped sources.** El Peruano and gob.pe aren't official APIs, so a site redesign silently cuts off data. The fetch fails cleanly, but you get zero documents from that source.
5. **No real budget numbers in live mode.** MEF Consulta Amigable can't be parsed, so the strongest rule, the budget cut, only works with the replay data.

**How it would scale well**
- **Fetch per source, not per user.** Documents are public: 10,000 teachers watching the same law need one fetch, then a matching step per watch. This is the key idea, and it keeps costs flat as users grow.
- **Call the AI only on candidates.** Use the keyword rules as a cheap filter and send only flagged documents to the model. That keeps the AI cost proportional to events, not to users × scans.
- Replace the in-memory event stream with a queue (Redis or similar), move scans to background workers, and add email or push notifications.
- Add a monitor that alerts *you*, the operator, when a source returns zero documents several runs in a row, so you can tell "quiet week" from "the scraper broke."

## 4. Is it a good tool for the world?

**Where it helps**
- People affected by a budget decision usually find out too late, when the scholarship call never opens. A publication can appear months earlier: in the 2026 replay, a Congress bill flagged the stalled call 108 days before classes started. That gap is real, especially for people who don't read the official gazette.
- The next steps (a transparency request, the right committee) turn worry into actions someone can actually take.
- It runs without the AI model, which makes it cheap, predictable and auditable. That matters for a civic tool.

**Where to be honest about limits**
- **A missed alert does more harm than no tool,** because people trust the silence. The UI should say "no threat *found in these sources*," not "you're safe."
- **False alarms:** keyword matches like "modifica" are noisy without the model. Too many WATCH alerts and people stop reading.
- **It only sees what has been published.** Budget negotiations happen before anything is published, so this is early warning, not inside information.
- **It depends on scraping** government sites. Check their terms, and push for official data feeds if this grows.
- **Next steps are guidance, not legal advice,** and the app should say so.

**Verdict:** it's a solid, honest prototype of something useful. The core idea (public documents, matched to personal plans, with actions) works, and you control the AI cost. To become a real tool it needs, in order:
1. notifications
2. accounts
3. shared fetching per source
4. a reliable budget data source
5. a measured false-alarm and missed-alert rate on real 2026 documents
