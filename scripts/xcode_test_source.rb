#!/usr/bin/env ruby
# frozen_string_literal: true

# 把测试源文件加入 AniXPlayerTests target（无宿主测试）。
#
# 用法:
#   ruby scripts/xcode_test_source.rb Mac/AniXPlayerTests/MembershipTests.swift
#   ruby scripts/xcode_test_source.rb Mac/AniXPlayerTests/A.swift Mac/AniXPlayerTests/B.swift
#
# 说明:
#   - 测试 target 的源文件不在主 App target 中；
#   - 新文件会放进与物理目录一致的 group；
#   - 已在工程里的源码（App / Share）直接复用原 file reference，不再重复创建；
#   - 重复执行是幂等的。

ENV['GEM_HOME'] = File.expand_path('~/.gem/ruby/2.6.0')
require 'xcodeproj'
require 'pathname'

ROOT = File.expand_path("#{__dir__}/..")
PROJECT_PATH = "#{ROOT}/Mac/AniXPlayer.xcodeproj"

if ARGV.empty?
  warn '用法: ruby scripts/xcode_test_source.rb Mac/AniXPlayerTests/FooTests.swift [...]'
  exit 1
end

project = Xcodeproj::Project.open(PROJECT_PATH)
target = project.targets.find { |t| t.name == 'AniXPlayerTests' }
abort '找不到 AniXPlayerTests target' unless target

tests_group = project.main_group.groups.find { |g| g.display_name == 'AniXPlayerTests' }
abort '找不到 AniXPlayerTests group' unless tests_group

# 物理目录 -> group 索引
def build_group_index(root_group)
  index = {}
  walk = lambda do |group|
    index[group.real_path.to_s] ||= group
    group.groups.each { |child| walk.call(child) }
  end
  walk.call(root_group)
  index
end

def ensure_dir_group(index, abs_dir)
  return index[abs_dir] if index.key?(abs_dir)

  parent_dir = File.dirname(abs_dir)
  return nil if parent_dir == abs_dir

  parent = ensure_dir_group(index, parent_dir)
  return nil unless parent

  name = File.basename(abs_dir)
  group = parent.new_group(name, name)
  index[abs_dir] = group
  group
end

def existing_reference(project, absolute)
  project.main_group.recursive_children.find do |object|
    next false unless object.is_a?(Xcodeproj::Project::Object::PBXFileReference)

    begin
      File.expand_path(object.real_path.to_s) == absolute
    rescue StandardError
      false
    end
  end
end

group_index = build_group_index(project.main_group)

ARGV.each do |arg|
  absolute = File.expand_path(arg, ROOT)
  unless File.exist?(absolute)
    warn "跳过（文件不存在）: #{absolute}"
    next
  end

  file_ref = existing_reference(project, absolute)
  created = false
  unless file_ref
    group = ensure_dir_group(group_index, File.dirname(absolute))
    unless group
      warn "找不到可用的 group: #{absolute}"
      next
    end

    relative = Pathname.new(absolute).relative_path_from(Pathname.new(group.real_path.to_s)).to_s
    file_ref = group.new_reference(relative)
    file_ref.source_tree = '<group>'
    created = true
  end

  already_added = target.source_build_phase.files.any? { |bf| bf.file_ref == file_ref }
  target.source_build_phase.add_file_reference(file_ref) unless already_added

  display = begin
    Pathname.new(absolute).relative_path_from(Pathname.new(ROOT)).to_s
  rescue StandardError
    absolute
  end
  status = if already_added
             'EXISTS'
           elsif created
             'ADDED'
           else
             'LINKED'
           end
  puts "[Tests] #{status}: #{display}"
end

project.save
