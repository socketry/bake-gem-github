# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2026, by Samuel Williams.

require "sus/shared"
require "sus/fixtures/temporary_directory_context"
require "bake/gem/github/platform"
require "fileutils"

module Bake
	module Gem
		module GitHub
			# Builds real packages, so that tests exercise the RubyGems package format.
			PackageContext = Sus::Shared("platform packages") do
				include Sus::Fixtures::TemporaryDirectoryContext
				
				let(:platform_options) {{"ruby" => "jruby-9.4", "build" => "bundle exec rake compile", "files" => ["lib/example.jar"]}}
				let(:platform) {Platform.new("java", platform_options)}
				let(:source) {{"lib/example.rb" => "module Example; end\n", "ext/extconf.rb" => "require 'mkmf'\n"}}
				let(:platform_source) {source.merge("lib/example.jar" => "Compiled classes")}
				
				# Build a package from the given sources, using the block to customize its specification.
				def build_package(directory, files, platform: "ruby", extensions: [], version: "1.0.1", modes: {})
					directory = File.join(root, directory)
					FileUtils.mkdir_p(directory)
					files.each do |name, content|
						path = File.join(directory, name)
						FileUtils.mkdir_p(File.dirname(path))
						File.binwrite(path, content)
						File.chmod(modes.fetch(name, 0644), path)
					end
					
					specification = ::Gem::Specification.new do |spec|
						spec.name = "example"
						spec.version = version
						spec.platform = platform
						spec.summary = "Example"
						spec.authors = ["Test"]
						spec.license = "MIT"
						spec.homepage = "https://example.com"
						spec.required_ruby_version = ">= 2.6"
						spec.files = files.keys
						spec.extensions = extensions
						yield spec if block_given?
					end
					
					Dir.chdir(directory) do
						::Gem::DefaultUserInteraction.use_ui(::Gem::SilentUI.new) do
							::Gem::Package.build(specification, true)
						end
					end
					
					return File.join(directory, specification.file_name)
				end
				
				let(:ruby_package) {build_package("ruby", source, extensions: ["ext/extconf.rb"])}
				let(:java_package) {build_package("java", platform_source, platform: "java")}
			end
		end
	end
end
