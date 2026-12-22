# Every AME skill, with no packages, permissions or instructions.
# Both staging boxes take it, so a change to a skill can be checked on ame-stg before review.
{ ... }:
{
  skills.ame-dev = ../../../../skills/ame-dev;
  skills.km = ../../../../skills/km;
  skills.handoff = ../../../../skills/handoff;
  skills.resume = ../../../../skills/resume;
}
