# Backlog

Ideas for this game that are not being worked on. Friction with the tools goes into `harness-backlog.md` in the repository root instead.

## Show the research papers in the credits

The behavior of the crowd is based on four research papers, for example how fast people walk and how long they are patient in a jam. They are listed in `app/credits.rb` with authors, title, link and what they are used for, but the game does not show them anywhere yet. That needs a credits screen, which fits best once there is a title screen or a menu.

## Small groups who walk together

Could make the crowd feel more real and alive. Right now everybody walks alone, but in two places where Moussaïd and others watched pedestrians, 55% and 70% of them walked in groups of two to four, side by side, bending into a V shape when it gets crowded ("The Walking Behaviour of Pedestrian Social Groups and Its Impact on Crowd Dynamics", 2010, https://www.ncbi.nlm.nih.gov/pmc/articles/PMC2850937/; only the summary was read so far). An idea on top of that, not from the paper: people wait for the others in their group, so somebody can get lost because of a friend.

## Make the game faster

With all 400 people walking, a tick takes 13.2 ms on average, and 16.7 ms is the limit for 60 FPS. About 1 in 8 ticks was over the limit in the first 30 seconds. The crowd takes most of that, about 0.027 ms per walking person; the shadow and drawing take about 2 ms in any case. (Measured headless on 24 December 2026.)

- A cheaper search for who is nearby when people look ahead: up to about 1 ms per tick.
- Draw the city from one prepared picture instead of its single parts: up to about 0.7 ms per tick.
- A short loading screen for the first tick, which takes about 0.7 seconds.
