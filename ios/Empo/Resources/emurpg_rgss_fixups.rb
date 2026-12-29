# SPDX-License-Identifier: GPL-3.0-only
#
# EmuRPG's own fix-up scripts for XP, VX and VX Ace games. MkxpCore names
# this file last in the preloadScript list of the engine's config, so it
# runs after the engine's preloads and the game's own, before the game's
# scripts. The "Fix-up scripts" setting of a game leaves it out.
#
# A fix checks for the exact thing it fixes and changes nothing else. A
# fix that raises is logged and skipped: the engine stops the game when
# $! is set after the preloads, so nothing may escape this file. The
# syntax works on Ruby 1.8, 1.9 and 3.1, as each game picks its version.
module EmuRPGFixups
  @applied = []

  def self.log(line)
    System.puts("[EmuRPG fix-ups] " + line) if defined?(System) && System.respond_to?(:puts)
  rescue Exception
    nil
  end

  # Runs one fix. A block that returns false found nothing to fix.
  def self.fix(name)
    unless yield == false
      @applied << name
      log(name)
    end
  rescue Exception => error
    log("#{name} failed: #{error.class}: #{error.message}")
  end

  def self.applied
    @applied.dup
  end
end

EmuRPGFixups.log("on")
