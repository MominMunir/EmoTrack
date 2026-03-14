## CBT Exercise Design Rationale for EmoTrack

This document explains **why** specific CBT micro‑interventions were chosen for module 1 of EmoTrack, and links them directly to the **research evidence** you cited in your FYP. The goal is to show that the app does not just show “generic tips”, but that each exercise is grounded in empirically supported CBT procedures for particular emotional states.

---

### 1. Low Mood / Sadness / Loneliness → Behavioral Activation Micro‑Task

**In‑app exercise:**  
`type: 'behavioral_activation'` – *“One small meaningful activity”*  
Shown when the dominant emotion label is **sadness / loneliness / low**.

**What the app asks the user to do**

- Pick **one very small, meaningful activity** (e.g., 5‑minute walk, texting a friend, tidying a small area).
- **Schedule** a time in the next 24 hours.
- Rate mood **before vs. after** the activity to notice change.

**Why this targets the cause, not just the symptom**

- In depression and low mood, a key maintaining mechanism is **behavioral withdrawal and avoidance** – people stop doing rewarding or valued activities, which deepens anhedonia and hopelessness.
- Behavioral Activation (BA) directly targets this **behavioral shutdown**, rather than only focusing on “thinking more positively”.

**Research basis**

- **Richards et al. (2016) – COBRA trial**  
  Richards, D.A. et al. (2016). *Cost and Outcome of Behavioural Activation versus Cognitive Behavioural Therapy for Depression (COBRA): a randomised, controlled, non‑inferiority trial.*  
  `https://www.sciencedirect.com/science/article/pii/S0140673616311400`
  - Large non‑inferiority RCT comparing **BA vs. full CBT** for depression.
  - BA was **non‑inferior** to CBT in reducing depressive symptoms and was more cost‑effective.
  - This supports using **activity scheduling / BA** as a standalone, focused intervention for low mood.

- **Dunn et al. (2019) – Anhedonia analysis of COBRA**  
  Dunn, B.D. et al. (2019). *How well do Cognitive Behavioural Therapy and Behavioural Activation for depression repair anhedonia? A secondary analysis of the COBRA randomised controlled trial.*  
  `https://ore.exeter.ac.uk/articles/journal_contribution/How_well_do_Cognitive_Behavioural_Therapy_and_Behavioural_Activation_for_depression_repair_anhedonia_A_secondary_analysis_of_the_COBRA_randomised_controlled_trial/29789600`
  - Both BA and CBT significantly improved **anhedonia** (loss of pleasure).
  - Supports the idea that **re‑engaging in small rewarding activities** is a mechanism for improving low mood.

- **Cuijpers et al. (2021) – Network meta‑analysis of CBT components**  
  Cuijpers, P. et al. (2021). *Cognitive restructuring, behavioral activation and cognitive‑behavioral therapy in the treatment of adult depression: A network meta‑analysis.*  
  `https://pubmed.ncbi.nlm.nih.gov/34264703/`
  - Compared **BA**, **cognitive restructuring**, and **full CBT**.
  - Found **no significant difference** in overall efficacy between BA and more complex CBT packages.
  - Justifies using **simple, focused BA micro‑tasks** in an app setting, especially for low mood.

**Mapping to EmoTrack**

- When the text model detects **sadness / loneliness / low**, the app offers a **BA‑style “one small meaningful activity” plan** to directly counter inactivity and anhedonia – the mechanism highlighted in these RCTs.

---

### 2. Anxiety / Fear → Worry Exposure Micro‑Exercise

**In‑app exercise:**  
`type: 'worry_exposure'` – *“Face one worry on purpose”*  
Shown when the dominant emotion label is **anxiety / fear**.

**What the app asks the user to do**

- Write **one clear worry** in a sentence.
- **Read it slowly** several times for ~2–3 minutes (out loud or silently).
- Observe how anxiety **changes without fighting or suppressing** the thought.

**Why this targets the cause**

- Generalized anxiety disorder (GAD) is maintained by **cognitive avoidance** (e.g., distracting from worries, suppressing them) and **intolerance of uncertainty**.
- **Worry exposure** deliberately brings the worry to mind and keeps it there long enough to:
  - Reduce avoidance.
  - Build tolerance of anxiety and uncertainty.
  - Weaken catastrophic predictions over repeated exposures.

**Research basis**

- **Ladouceur et al. (2009) – Worry exposure vs. applied relaxation RCT**  
  Ladouceur, R. et al. (2009). *Worry exposure versus applied relaxation in the treatment of generalized anxiety disorder.*  
  `https://pubmed.ncbi.nlm.nih.gov/19218829/`
  - Randomized trial comparing **worry exposure (WE)** with **applied relaxation** for GAD.
  - Both conditions showed **large pre–post effect sizes** on worry and anxiety.
  - WE alone (a relatively “pure” exposure component) produced clinically significant improvements, supporting its use as a focused procedure.

- **Laing et al. (2010) – Unified worry exposure protocol (pilot)**  
  Laing, A. et al. (2010). *Towards a Unified Worry Exposure Protocol for Generalised Anxiety Disorder: A Pilot Study.*  
  `https://www.cambridge.org/core/journals/behaviour-change/article/abs/towards-a-unified-worry-exposure-protocol-for-generalised-anxiety-disorder-a-pilot-study/E9A9BC9D696C9C47CB409E29EEA1CAF4`
  - Developed and piloted a **structured worry exposure protocol**.
  - Demonstrated reductions in pathological worry and anxiety via repeated imaginal exposure to feared outcomes.

**Mapping to EmoTrack**

- When EmoTrack detects **anxiety / fear**, it offers a **brief worry‑exposure style exercise** rather than just relaxation:
  - This aligns with RCT evidence that **directly facing worries** (not avoiding them) is an active treatment ingredient for GAD.
  - The micro‑exercise is a low‑intensity version that fits within a phone interaction while keeping the same mechanism (repeated, deliberate contact with feared thoughts).

---

### 3. Anger / Irritability → Anger Log + Cognitive Reappraisal

**In‑app exercise:**  
`type: 'thought_record'` – *“Slow down your anger”*  
Shown when the model detects **anger / frustration**.

**What the app asks the user to do**

- Write **what happened** just before anger (the **trigger**).
- Write the **main angry thought** (e.g., “This is so unfair”).
- Generate at least **one alternative, more balanced interpretation**.

**Why this targets the cause**

- CBT models of anger highlight:
  - **Hostile or unfairness appraisals** (“They did this on purpose”, “No one respects me”) as drivers of angry outbursts.
  - **Automatic interpretations** of disrespect/unfairness amplify physiological arousal.
- **Cognitive reappraisal** and **anger thought records** directly modify these **maladaptive appraisals**, not just the physiological symptom.

**Research basis**

- **Del Vecchio et al. (2014) – Online cognitive treatment for problematic anger**  
  Del Vecchio, T. et al. (2014). *Effects of online cognitive treatment for problematic anger: a randomized controlled trial.*  
  `https://pubmed.ncbi.nlm.nih.gov/25065452/`
  - RCT of a **web‑based CBT program** for problematic anger.
  - Included components like **cognitive restructuring** and anger monitoring.
  - Showed **significant reductions** in anger scores compared with control, supporting digital delivery of CBT anger content.

- **Mairean et al. (2021) – Internet CBT emotion regulation for anger**  
  Mairean, C. et al. (2021). *Targeting maladaptive anger with brief therapist‑supported internet‑delivered emotion regulation treatments: A randomized controlled trial.*  
  `https://psycnet.apa.org/doiLanding?doi=10.1037%2Fccp0000769`
  - Compared **mindful emotion awareness**, **cognitive reappraisal**, and a **combined** treatment for maladaptive anger.
  - The **combined condition (MEA + reappraisal)** had the strongest effects on **anger expression, aggression, and rumination**.
  - Confirms that **cognitive reappraisal** is an effective mechanism that can be delivered in brief, structured online modules.

- **Del Vecchio et al. (2014) – Anger management group programme RCT**  
  Del Vecchio, T. et al. (2014). *A randomized controlled trial to assess an anger management group programme.*  
  `https://www.cambridge.org/core/journals/the-cognitive-behaviour-therapist/article/abs/randomized-controlled-trial-to-assess-an-anger-management-group-programme/869D06DD8D862E131C2ED714A0616A75`
  - Group CBT anger management with structured sessions focusing on anger triggers, thoughts, and responses.
  - Demonstrated **significant reductions in anger symptoms**.

**Mapping to EmoTrack**

- When EmoTrack detects **anger**, it offers a **mini anger thought record**:
  - Log **trigger → thought → alternative thought**.
  - This mirrors the core **reappraisal and cognitive restructuring** elements tested in the RCTs above, but compressed into a phone‑friendly step list.

---

### 4. Calm / Neutral States → Box Breathing (Stabilization)

**In‑app exercise:**  
`type: 'breathing'` – *“4×4 box breathing”*  
Shown when no strong negative emotion is detected, or as the **default** recommendation.

**What the app asks the user to do**

- Inhale 4 seconds → Hold 4 seconds → Exhale 4 seconds → Pause 4 seconds.
- Repeat cycles for a few minutes.

**Why this is included**

- When the user is already relatively calm, it may not be appropriate to push into exposure or deep cognitive restructuring.
- A **simple autonomic stabilization exercise** supports:
  - Consolidating a calmer state.
  - Increasing **body awareness** and emotional regulation capacity.
- While **box breathing** itself is more strongly supported in physiological and stress‑management literature than in specific CBT RCTs, it is widely integrated into **CBT and MBCT protocols** as a skills component.

**Research context**

- **Mindfulness‑based Cognitive Therapy (MBCT) trials** show that adding **mindfulness/awareness practices** to CBT‑style cognitive work:
  - Helps with relapse prevention in depression and emotional regulation more broadly.
  - Example: Eisendrath, S.J. et al. (2016). *A Randomized Controlled Trial of Mindfulness‑Based Cognitive Therapy for Treatment‑Resistant Depression.*  
    `https://ncbi.nlm.nih.gov/pmc/articles/PMC4756643/`
  - Example: Kuyken, W. et al. (2015). *Effectiveness and cost‑effectiveness of mindfulness‑based cognitive therapy compared with maintenance antidepressant treatment in the prevention of depressive relapse or recurrence (PREVENT).*  
    `https://www.thelancet.com/journals/lancet/article/PIIS0140-6736(14)62222-4/fulltext`

**Mapping to EmoTrack**

- EmoTrack uses **box breathing** as a brief, structured **mind–body regulation skill** that can be offered when:
  - No strong negative emotion dominates, or
  - As a safe default when other information is missing.

---

### 5. Explainable AI (XAI) Word Highlighting

**In‑app feature:**  
The app maintains a small **emotion lexicon** (e.g., “tired, overwhelmed, hopeless” for sadness; “worried, anxious, panic” for anxiety). After the **text emotion classifier** predicts a label, EmoTrack:

- Scans the user’s text for **matches with that label’s lexicon**.
- Highlights those words/phrases as **emotion cues**.
- Shows them in the **XAI box** as “what stood out” to the system.

**Rationale**

- Many neural text classifiers (e.g., BERT‑based models) do not expose native attention weights via TFLite in a straightforward way in a mobile app.
- A **lexicon‑based explanation layer**:
  - Is easy to compute on‑device.
  - Is interpretable to users (they can see the exact words that were salient).
  - Connects to CBT psychoeducation: showing that **specific words** (e.g., “hopeless”, “overwhelmed”) reflect underlying emotional themes.

**Connection to CBT**

- CBT routinely uses **thought records** and **emotion word lists** to help clients:
  - Label their emotions.
  - Identify **emotion‑laden words and thoughts**.
- EmoTrack’s lexicon‑based highlighting mirrors this practice in an automated way, making the ML output **transparent** and mapping it to **CBT concepts** (e.g., “this word suggests sadness / anxiety / anger”).

---

### 6. Summary of Cause‑Level Targeting

- **Sadness / Low / Loneliness → Behavioral Activation:**  
  Targets **withdrawal and anhedonia**, supported by BA and CBT RCTs (COBRA, meta‑analysis).

- **Anxiety / Fear → Worry Exposure:**  
  Targets **cognitive avoidance and intolerance of uncertainty**, as in GAD worry‑exposure trials.

- **Anger / Frustration → Anger Thought Record / Reappraisal:**  
  Targets **hostile/unfairness appraisals** driving anger, supporting reduction of anger and aggression in RCTs.

- **Calm / Neutral → Breathing / Mindfulness:**  
  Supports **autonomic regulation** and relapse prevention, consistent with MBCT and CBT skills protocols.

By linking each micro‑exercise to a **specific maintaining mechanism** identified in the research (not just the surface symptom), EmoTrack’s CBT module can be defended in your FYP write‑up as **mechanism‑driven and evidence‑aligned**, rather than purely heuristic or ad‑hoc.

