#!/usr/bin/env ruby
# frozen_string_literal: true

module Overcommit
  module Hook
    module PrePush
      # Prevents pushes to protected branches, except promoting commits that
      # are already on the remote's master (e.g. fast-forwarding production
      # to reviewed, merged code).
      class ProtectedBranchCheck < Base
        PROTECTED_BRANCHES = %w[master main dragula production staging].freeze

        def run
          return :pass if pushed_refs.empty?

          protected_pushes = pushed_refs.select do |pushed_ref|
            PROTECTED_BRANCHES.include?(branch_name(pushed_ref)) && !promotion_of_reviewed_code?(pushed_ref)
          end

          return :pass if protected_pushes.empty?

          remote_branch = branch_name(protected_pushes.first)

          error_message = <<~ERROR

            ❌ ERROR: Direct push to '#{remote_branch}' is not allowed!

            You are trying to push to a protected branch.

            Please follow the proper workflow:
              1. Create a feature branch:
                 git checkout -b feature/your-feature-name
              2. Cherry-pick or commit your changes to the feature branch
              3. Push the feature branch:
                 git push -u origin feature/your-feature-name
              4. Create a Pull Request:
                 gh pr create --title "Title" --body "Description"

            If you already committed to #{remote_branch} by mistake:
              1. Create a feature branch from current state:
                 git checkout -b feature/your-feature-name
              2. Reset #{remote_branch} to origin:
                 git checkout #{remote_branch}
                 git reset --hard origin/#{remote_branch}
              3. Go back to your feature branch and push:
                 git checkout feature/your-feature-name
                 git push -u origin feature/your-feature-name
              4. Create a PR from the feature branch

            See AGENTS.md for complete workflow details.

          ERROR

          [:fail, error_message]
        end

        private

        def branch_name(pushed_ref)
          pushed_ref.remote_ref.sub(%r{\Arefs/heads/}, '')
        end

        # A non-destructive push of a commit already reachable from the
        # remote's master has been reviewed via PR, so it's safe to promote.
        def promotion_of_reviewed_code?(pushed_ref)
          return false if pushed_ref.deleted? || pushed_ref.forced?

          execute(%W[git merge-base --is-ancestor #{pushed_ref.local_sha1}
                     refs/remotes/#{remote_name}/master]).success?
        end
      end
    end
  end
end
