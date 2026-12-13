-- profile.lua: how much AI traffic at each hour, per kind of day.
--
-- Each list has 24 numbers, one per hour from 00:00 to 23:00, as a share of the base amount
-- (1.0 = the base, 0.5 = half, 1.3 = 30 % more). Between two hours the planner blends.
-- (Passengers have their own schedule in percent of the map, edited in the game: Ctrl+Shift+P.)
-- Change the numbers and save: the game loads the plugin again within a second.

return {
  traffic = {
    --          0    1    2    3    4    5    6    7    8    9   10   11   12   13   14   15   16   17   18   19   20   21   22   23
    weekday  = { .15, .10, .08, .08, .12, .35, .75, 1.3, 1.2, .85, .75, .80, .90, .90, .95, 1.1, 1.3, 1.3, 1.0, .75, .55, .45, .35, .22 },
    saturday = { .25, .18, .12, .10, .10, .15, .25, .40, .60, .80, .95, 1.0, 1.0, 1.0, .95, .90, .90, .85, .75, .60, .50, .45, .40, .32 },
    sunday   = { .30, .22, .15, .10, .08, .10, .15, .22, .32, .45, .60, .70, .75, .72, .70, .70, .70, .65, .60, .50, .40, .32, .25, .20 },
  },
}
