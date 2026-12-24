# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2026, by Samuel Williams.

require "bake/gem/github/package_context"
require "yaml"

describe Bake::Gem::GitHub::Platform do
	include Bake::Gem::GitHub::PackageContext
	
	with ".load" do
		it "has no additional platforms by default" do
			expect(subject.load({})).to be == []
		end
		
		it "loads configured platforms" do
			platforms = subject.load("platforms" => {"java" => platform_options})
			
			expect(platforms.map(&:name)).to be == ["java"]
			expect(platforms.first).to have_attributes(ruby: be == "jruby-9.4", build: be == "bundle exec rake compile", files: be == ["lib/example.jar"])
			expect(platforms.first.file_name("example", "1.0.1")).to be == "example-1.0.1-java.gem"
		end
		
		[
			nil, ["java"], {"ruby" => {}}, {"../java" => {}}, {"java" => nil}, {"java" => {"ruby" => "jruby"}},
			{"java" => {"ruby" => "jruby", "build" => "", "files" => ["a"]}},
			{"java" => {"ruby" => "jruby", "build" => "rake", "files" => []}},
			{"java" => {"ruby" => "jruby", "build" => "rake", "files" => ["/a"]}},
			{"java" => {"ruby" => "jruby", "build" => "rake", "files" => ["a"], "secrets" => true}},
		].each do |platforms|
			it "rejects invalid platforms", unique: platforms.inspect do
				expect{subject.load("platforms" => platforms)}.to raise_exception(ArgumentError)
			end
		end
	end
	
	with "#verify" do
		def verify(path)
			platform.verify(path, ruby_package)
		end
		
		it "accepts the same source with the declared files and without extensions" do
			expect{verify(java_package)}.not.to raise_exception
		end
		
		it "rejects a missing package" do
			expect{verify(File.join(root, "example-1.0.1-java.gem"))}.to raise_exception(RuntimeError, message: be =~ /Missing package/)
		end
		
		it "rejects the wrong platform, version or filename" do
			[
				build_package("other", platform_source, platform: "x86_64-linux"),
				build_package("version", platform_source, platform: "java", version: "1.0.2"),
				File.join(root, "example-1.0.1.gem").tap{|path| FileUtils.cp(java_package, path)},
			].each do |path|
				expect{verify(path)}.to raise_exception(RuntimeError, message: be =~ /not for the java platform/)
			end
		end
		
		it "rejects another platform using the expected filename" do
			path = File.join(root, "example-1.0.1-java.gem")
			FileUtils.cp(build_package("other", platform_source, platform: "x86_64-linux"), path)
			
			expect{verify(path)}.to raise_exception(RuntimeError, message: be =~ /not for the java platform/)
		end
		
		{
			"dependencies" => proc{|spec| spec.add_dependency("unexpected", ">= 0")},
			"executables" => proc{|spec| spec.executables = ["example"]; spec.files += ["bin/example"]},
			"post_install_message" => proc{|spec| spec.post_install_message = "Changed"},
			"metadata" => proc{|spec| spec.metadata["homepage_uri"] = "https://example.org"},
			"required_ruby_version" => proc{|spec| spec.required_ruby_version = ">= 1"},
			"raw_require_paths" => proc{|spec| spec.require_paths = ["ext"]},
		}.each do |attribute, change|
			it "rejects different metadata", unique: attribute do
				path = build_package("changed", platform_source.merge("bin/example" => ""), platform: "java", &change)
				
				expect{verify(path)}.to raise_exception(RuntimeError, message: be =~ /different metadata: #{attribute}/)
			end
		end
		
		it "rejects extensions which the ruby package does not have" do
			path = build_package("changed", platform_source, platform: "java", extensions: ["lib/example.rb"])
			
			expect{verify(path)}.to raise_exception(RuntimeError, message: be =~ /unexpected extensions/)
		end
		
		it "rejects changed, missing, undeclared and absent files" do
			{
				"lib/example.rb" => platform_source.merge("lib/example.rb" => "Changed"),
				"ext/extconf.rb" => platform_source.reject{|name, _| name == "ext/extconf.rb"},
				"lib/extra.rb" => platform_source.merge("lib/extra.rb" => "Undeclared"),
				"lib/example.jar" => source,
			}.each_with_index do |(name, files), index|
				path = build_package("changed-#{index}", files, platform: "java")
				
				expect{verify(path)}.to raise_exception(RuntimeError, message: be =~ /different contents: #{Regexp.escape(name)}\./)
			end
		end
		
		it "rejects changed file modes" do
			path = build_package("changed", platform_source, platform: "java", modes: {"lib/example.rb" => 0755})
			
			expect{verify(path)}.to raise_exception(RuntimeError, message: be =~ /different contents: lib\/example.rb/)
		end
		
		it "rejects a link in place of a declared file" do
			FileUtils.mkdir_p(File.join(root, "linked/lib"))
			File.symlink("example.rb", File.join(root, "linked/lib/example.jar"))
			path = build_package("linked", source, platform: "java"){|spec| spec.files += ["lib/example.jar"]}
			
			expect{verify(path)}.to raise_exception(RuntimeError, message: be =~ /different contents: lib\/example.jar/)
		end
		
		it "rejects a declared file which the ruby package already contains" do
			package = build_package("both", platform_source)
			
			expect{platform.verify(java_package, package)}.to raise_exception(RuntimeError, message: be =~ /already contains/)
		end
		
		# Rewrite the outer archive, as a build job could:
		def rewrite(path)
			entries = File.open(path, "rb"){|file| ::Gem::Package::TarReader.new(file).map{|entry| [entry.full_name, entry.read]}}
			yield entries
			File.open(path, "wb") do |file|
				::Gem::Package::TarWriter.new(file) do |archive|
					entries.each{|name, content| archive.add_file_simple(name, 0444, content.bytesize){|entry| entry.write(content)}}
				end
			end
			
			return path
		end
		
		def compress(entries)
			output = StringIO.new("".b)
			Zlib::GzipWriter.wrap(output) do |gzip|
				archive = ::Gem::Package::TarWriter.new(gzip)
				entries.each{|name, content| archive.add_file_simple(name, 0100644, content.bytesize){|entry| entry.write(content)}}
				archive.close
			end
			
			return output.string
		end
		
		it "rejects additional and duplicate package entries" do
			[["extra", "content"], ["metadata.gz", "content"], ["data.tar.gz.sig", "content"]].each do |entry|
				copy = File.join(root, "copy/example-1.0.1-java.gem")
				FileUtils.mkdir_p(File.dirname(copy))
				FileUtils.cp(java_package, copy)
				
				expect{verify(rewrite(copy){|entries| entries << entry})}.to raise_exception(RuntimeError, message: be =~ /Unexpected package entries/)
			end
		end
		
		it "rejects contents which do not match the package checksums" do
			path = rewrite(java_package){|entries| entries.assoc("data.tar.gz")[1] = compress(platform_source.merge("lib/example.rb" => "Changed"))}
			
			expect{verify(path)}.to raise_exception(Gem::Package::FormatError, message: be =~ /checksum/i)
		end
		
		# Replace the packaged files and update the checksums to match.
		def replace_data(path, data)
			rewrite(path) do |entries|
				entries.assoc("data.tar.gz")[1] = data
				checksums = {"SHA256" => {"metadata.gz" => Digest::SHA256.hexdigest(entries.assoc("metadata.gz")[1]), "data.tar.gz" => Digest::SHA256.hexdigest(data)}}
				entries.assoc("checksums.yaml.gz")[1] = Zlib.gzip(YAML.dump(checksums))
			end
		end
		
		it "rejects duplicate files with valid checksums" do
			path = replace_data(java_package, compress([["lib/example.rb", "Changed"], *platform_source]))
			
			expect{verify(path)}.to raise_exception(RuntimeError, message: be =~ /Duplicate package file: lib\/example.rb/)
		end
		
		it "rejects files which RubyGems ignores but other tools extract" do
			hidden = compress("lib/hidden.rb" => "Hidden")
			archive = Zlib.gunzip(compress(platform_source))
			
			[compress(platform_source) + hidden, Zlib.gzip(archive + Zlib.gunzip(hidden))].each do |data|
				path = replace_data(java_package, data)
				
				expect{verify(path)}.to raise_exception(RuntimeError, message: be =~ /after the package files/)
			end
		end
	end
end
