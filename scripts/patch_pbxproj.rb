#!/usr/bin/env ruby
# patch_pbxproj.rb — 给宿主 Xcode project 两个 configuration 注入 CODE_SIGN_ENTITLEMENTS
#
# 用法:
#   ruby patch_pbxproj.rb <path/to/App.xcodeproj> <target_name> <entitlements_relative_path>
#
# 例:
#   ruby patch_pbxproj.rb /path/to/YourApp.xcodeproj YourApp YourApp/YourApp.entitlements
#
# 依赖: gem install xcodeproj

begin
  require 'xcodeproj'
rescue LoadError
  abort "❌ 需要先 `gem install xcodeproj`"
end

project_path   = ARGV[0] or abort "用法: ruby patch_pbxproj.rb <xcodeproj> <target 名> <entitlements 相对路径>"
target_name    = ARGV[1] or abort "用法: ruby patch_pbxproj.rb <xcodeproj> <target 名> <entitlements 相对路径>"
entitlements   = ARGV[2] or abort "用法: ruby patch_pbxproj.rb <xcodeproj> <target 名> <entitlements 相对路径>"

project = Xcodeproj::Project.open(project_path)
target  = project.native_targets.find { |t| t.name == target_name }
abort "❌ 未找到 target '#{target_name}'" unless target

target.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = entitlements
  puts "✅ [#{config.name}] CODE_SIGN_ENTITLEMENTS = #{entitlements}"
end

project.save
puts "✅ pbxproj 保存完成"
