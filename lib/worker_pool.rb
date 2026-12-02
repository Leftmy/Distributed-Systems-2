# frozen_string_literal: true

module WebDataCollector
  # Пул потоків для паралельних мережевих операцій. Помилка одного елемента
  # не зупиняє решту: вона повертається в Result. Порядок результатів збережено.
  class WorkerPool
    Result = Struct.new(:input, :value, :error)

    def initialize(size)
      @size = size
    end

    def map(inputs)
      inputs = inputs.to_a
      results = Array.new(inputs.size)
      queue = Queue.new
      inputs.each_with_index { |input, index| queue << [input, index] }
      queue.close

      threads = Array.new([@size, inputs.size].min) do
        Thread.new do
          while (job = queue.pop)
            input, index = job
            results[index] = begin
              Result.new(input, yield(input), nil)
            rescue StandardError => e
              Result.new(input, nil, e)
            end
          end
        end
      end
      threads.each(&:join)
      results
    end
  end
end
