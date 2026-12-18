require 'overcommit'
require 'overcommit/hook_context/base'
require 'overcommit/hook_context/pre_push'
require 'overcommit/hook/pre_push/base'
require_relative '../../../.git-hooks/pre_push/protected_branch_check'

RSpec.describe Overcommit::Hook::PrePush::ProtectedBranchCheck do
  let(:zero) { '0' * 40 }
  let(:sha) { 'a' * 40 }
  let(:old_sha) { 'b' * 40 }
  let(:context) { double('context', remote_name: 'origin', pushed_refs: refs) }
  let(:hook) { described_class.new(Overcommit::ConfigurationLoader.default_configuration, context) }

  def ref(remote_branch, local_sha: sha, remote_sha: old_sha, forced: false)
    pushed = Overcommit::HookContext::PrePush::PushedRef.new(
      "refs/heads/#{remote_branch}", local_sha, "refs/heads/#{remote_branch}", remote_sha
    )
    allow(pushed).to receive(:forced?).and_return(forced)
    pushed
  end

  def on_origin_master(value)
    allow(hook).to receive(:execute)
      .with(%W[git merge-base --is-ancestor #{sha} refs/remotes/origin/master])
      .and_return(double(success?: value))
  end

  def status
    Array(hook.run).first
  end

  context 'when pushing a feature branch' do
    let(:refs) { [ref('feature/foo')] }

    it('passes') { expect(status).to eq :pass }
  end

  context 'when a feature branch name ends in a protected name' do
    let(:refs) { [ref('feature/production')] }

    it('passes') { expect(status).to eq :pass }
  end

  context 'when promoting a commit already on origin/master to production' do
    let(:refs) { [ref('production')] }

    before { on_origin_master(true) }

    it('passes') { expect(status).to eq :pass }
  end

  context 'when pushing a commit not on origin/master to production' do
    let(:refs) { [ref('production')] }

    before { on_origin_master(false) }

    it('fails') { expect(status).to eq :fail }
  end

  context 'when pushing new commits to master' do
    let(:refs) { [ref('master')] }

    before { on_origin_master(false) }

    it('fails') { expect(status).to eq :fail }
  end

  context 'when force-pushing a reviewed commit to production' do
    let(:refs) { [ref('production', forced: true)] }

    before { on_origin_master(true) }

    it('fails') { expect(status).to eq :fail }
  end

  context 'when deleting production' do
    let(:refs) { [ref('production', local_sha: zero)] }

    it('fails') { expect(status).to eq :fail }
  end
end
