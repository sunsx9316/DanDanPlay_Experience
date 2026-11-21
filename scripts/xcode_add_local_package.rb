#!/usr/bin/env ruby
# frozen_string_literal: true

# 把本地 SwiftPM 包加入 macOS 工程（幂等）。
#
# 用法:
#   ruby scripts/xcode_add_local_package.rb --path ../../AniXBTKit --product AniXBT \
#     --targets AniXPlayer,AniXPlayerTests
#
# 说明:
#   - 只支持 Mac 工程；
#   - 相对路径相对于 Mac/ 工程目录解析并写入工程；
#   - 重复执行不会重复添加引用。

ENV['GEM_HOME'] = File.expand_path('~/.gem/ruby/2.6.0')
require 'xcodeproj'
require 'pathname'

ROOT = File.expand_path("#{__dir__}/..")
PROJECT_PATH = "#{ROOT}/Mac/AniXPlayer.xcodeproj"

args = {}
ARGV.each_slice(2) do |key, value|
  case key
  when '--path' then args[:path] = value
  when '--product' then args[:product] = value
  when '--targets' then args[:targets] = value.to_s.split(',')
  else abort "未知参数: #{key}"
  end
end

abort '缺少 --path/--product/--targets' unless args[:path] && args[:product] && args[:targets]

project = Xcodeproj::Project.open(PROJECT_PATH)
absolute = File.expand_path(args[:path], "#{ROOT}/Mac")
abort "包路径不存在: #{absolute}" unless Dir.exist?(absolute)

relative = Pathname.new(absolute).relative_path_from(Pathname.new("#{ROOT}/Mac")).to_s

reference = project.root_object.package_references.find do |ref|
  ref.is_a?(Xcodeproj::Project::Object::XCLocalSwiftPackageReference) &&
    ref.relative_path == relative
end

unless reference
  reference = project.new(Xcodeproj::Project::Object::XCLocalSwiftPackageReference)
  reference.relative_path = relative
  project.root_object.package_references << reference
  puts "[SPM] added local package: #{relative}"
end

args[:targets].each do |target_name|
  target = project.targets.find { |t| t.name == target_name }
  abort "找不到 target: #{target_name}" unless target

  dependency = target.package_product_dependencies.find { |d| d.product_name == args[:product] }
  unless dependency
    dependency = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
    dependency.product_name = args[:product]
    dependency.package = reference
    target.package_product_dependencies << dependency
    puts "[SPM] #{target_name}: added product #{args[:product]}"
  end

  linked = target.frameworks_build_phase.files.any? { |f| f.product_ref == dependency }
  unless linked
    build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
    build_file.product_ref = dependency
    target.frameworks_build_phase.files << build_file
    puts "[SPM] #{target_name}: linked #{args[:product]}"
  end
end

project.save
puts '[SPM] saved'
