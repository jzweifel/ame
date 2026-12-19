# Only the AME skills, with no packages, permissions or instructions.
# stg-b takes it so it can run /handoff and /resume, and stays otherwise close to a company-only box.
{ ... }:
{
  skills.km = ../../../../skills/km;
  skills.handoff = ../../../../skills/handoff;
  skills.resume = ../../../../skills/resume;
}
