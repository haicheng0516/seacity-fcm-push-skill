#!/usr/bin/env ruby
# patch_podfile.rb — 在宿主 Podfile 的 target 块中追加 FirebaseCore + FirebaseMessaging
#
# 用法:
#   ruby patch_podfile.rb <path/to/Podfile> <target_name>
#
# 例:
#   ruby patch_podfile.rb /path/to/YourApp/Podfile YourApp
#
# 脚本是幂等的：如果 FirebaseMessaging 已存在则不重复追加。

podfile_path = ARGV[0] or abort "用法: ruby patch_podfile.rb <Podfile 路径> <target 名>"
target_name  = ARGV[1] or abort "用法: ruby patch_podfile.rb <Podfile 路径> <target 名>"
abort "Podfile 不存在: #{podfile_path}" unless File.exist?(podfile_path)

content = File.read(podfile_path)

if content.include?("FirebaseMessaging")
  puts "ℹ️  FirebaseMessaging 已存在，跳过"
  exit 0
end

# 在 target 'xxx' do ... end 块的最后一行 end 前插入 pod 行
target_pattern = /target\s+['"]#{Regexp.escape(target_name)}['"]\s+do([\s\S]*?)\n(\s*)end/m
unless content =~ target_pattern
  abort "❌ 在 Podfile 中未找到 target '#{target_name}' 块"
end

insertion = "\n  # Push Notifications (Firebase)\n  pod 'FirebaseCore'\n  pod 'FirebaseMessaging'\n"

patched = content.sub(target_pattern) do
  inner_body = $1
  indent = $2
  "target '#{target_name}' do#{inner_body}#{insertion}#{indent}end"
end

File.write(podfile_path, patched)
puts "✅ Podfile 已追加 FirebaseCore + FirebaseMessaging"
puts "   下一步: cd #{File.dirname(podfile_path)} && pod install"
