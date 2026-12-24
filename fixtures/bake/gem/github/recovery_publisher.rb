# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2026, by Samuel Williams.

require "bake/gem/github/publisher"
require "bake/gem/github/recovery_registry"

module Bake
	module Gem
		module GitHub
			# A simulated registry and GitHub finalizer. Core content validation has its own
			# real-repository integration tests; this fixture exercises interruption/retry.
			class RecoveryPublisher < Publisher
				attr_accessor :fail_release, :fail_attestation, :fail_receipt_verification
				attr_accessor :releases, :artifacts, :fail_preservation, :stale_release_list, :fail_preservation_after
				attr_accessor :fail_push, :fail_registry
				attr_reader :commands, :stored_files, :remote_digests, :platform_artifacts
				
				def initialize(root)
					super(root, registry: RecoveryRegistry.new(self))
					@commands = []
					@releases = []
					@artifacts = []
					@stored_files = {}
					@remote_digests = {}
					@platform_artifacts = {}
					@release = Object.new
					def @release.resolve(reference)
						"a" * 40
					end
					def @release.validate(**options)
						{name: "example", version: "1.0.1", commit: "a" * 40}
					end
				end
				
				# The published digest of the ruby package.
				def remote_digest
					@remote_digests["ruby"]
				end
				
				def remote_digest=(digest)
					@remote_digests["ruby"] = digest
				end
				
				def uploads
					@commands.select{|arguments| arguments[0, 2] == ["gem", "push"]}.map{|arguments| File.basename(arguments[2])}
				end
				
				def merged(number)
					{"merge_commit_sha" => "a" * 40, "number" => 42, "html_url" => "https://github.com/socketry/example/pull/42"}
				end
				
				def system(*arguments, **options)
					@commands << arguments
					
					raise "Attestation verification failed" if @fail_attestation && arguments[0, 3] == ["gem", "exec", "sigstore-cli:0.2.3"]
					if @fail_receipt_verification && arguments[0, 3] == ["gh", "attestation", "verify"] && arguments[3].end_with?("/release.json")
						raise "Receipt attestation verification failed"
					end
					if arguments[0, 2] == ["gem", "push"]
						file = File.basename(arguments[2])
						raise "Upload failed: #{file}" if file == @fail_push
						
						package = receipt_packages(load_receipt).find{|package| package.fetch(:file) == file}
						@remote_digests[package.fetch(:platform)] = package.fetch(:sha256)
					end
					case arguments[0, 3]
					when ["gh", "release", "upload"]
						raise "Preservation failed" if @fail_preservation || (@fail_preservation_after && @stored_files.size >= @fail_preservation_after)
						file = arguments[4]
						@stored_files[File.basename(file)] = File.binread(file)
						@releases.first.fetch("assets") << {"name" => File.basename(file), "digest" => "sha256:#{Digest::SHA256.file(file).hexdigest}"}
					when ["gh", "release", "download"], ["gh", "run", "download"]
						if index = arguments.index("--output")
							File.binwrite(arguments[index + 1], @stored_files.fetch("release.tar"))
						elsif files = @platform_artifacts[arguments[arguments.index("--name").to_i + 1]]
							path = arguments[arguments.index("--dir") + 1]
							files.each{|name, content| File.binwrite(File.join(path, name), content)}
						else
							path = arguments[arguments.index("--dir") + 1]
							@stored_files.each{|name, content| File.binwrite(File.join(path, name), content)}
						end
					when ["gh", "release", "edit"]
						raise "GitHub unavailable after upload" if @fail_release
						@releases.first["draft"] = false
					when ["gem", "exec", "sigstore-cli:0.2.3"], ["gh", "attestation", "verify"]
						# The fixture records signature verification without calling external tools.
					else
						unless arguments[0, 2] == ["gem", "push"] || arguments[0, 2] == ["git", "tag"] ||
							(arguments.first == "git" && arguments.include?("push"))
							raise "Unexpected command: #{arguments.inspect}"
						end
					end
					
					return true
				end
				
				def readlines(*arguments, **options)
					@commands << arguments
					if arguments[0, 2] == ["gh", "api"]
						if arguments[2] == "graphql"
							tag = arguments.find{|argument| argument.start_with?("tag=")}.delete_prefix("tag=")
							index = @releases.index{|release| release.fetch("tag_name") == tag}
							return [JSON.generate(data: {repository: {release: index && {databaseId: index + 1}}})]
						end
						if arguments.include?("POST")
							release = JSON.parse(File.read(arguments[arguments.index("--input") + 1])).merge("assets" => [])
							@releases << release
							return [JSON.generate(release)]
						end
						raise "Unexpected GitHub request: #{arguments.inspect}" unless arguments[2, 2] == ["--paginate", "--slurp"]
						
						releases = @releases.each_with_index.map{|release, index| release.merge("id" => index + 1)}
						return [JSON.generate([@stale_release_list ? [] : releases])]
					end
					
					if arguments[0, 3] == ["git", "tag", "--list"] || arguments[0, 3] == ["git", "ls-remote", "--tags"]
						return []
					end
					
					raise "Unexpected command: #{arguments.inspect}"
				end
				
				def api(path)
					return @releases.fetch(Integer(path.delete_prefix("releases/")) - 1) if path.start_with?("releases/")
					return {"artifacts" => @artifacts} if path.match?(%r{\Aactions/runs/\d+/artifacts\?per_page=100\z})
					
					raise "Unexpected API path: #{path}"
				end
				
				private
				
				def gem_command(*arguments)
					system("gem", *arguments, chdir: @root)
				end
				
				def guard_environment
				end
				
			end
		end
	end
end
